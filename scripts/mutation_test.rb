#!/usr/bin/env ruby
# frozen_string_literal: true

# Mutation testing for the reference spec suite (asciichem-ruby#354).
#
# Injects small source changes into lib/asciichem and checks that the
# related specs fail on each (the mutant is killed). A surviving mutant
# marks a behaviour the spec suite does not pin. Zero new dependencies:
# the generator, runner, and reporter are stdlib-only.
#
#   bundle exec ruby scripts/mutation_test.rb                    # core scope
#   bundle exec ruby scripts/mutation_test.rb --limit 40 --budget 300
#   bundle exec ruby scripts/mutation_test.rb --all --budget 3600
#   bundle exec ruby scripts/mutation_test.rb --paths lib/asciichem/model/atom.rb
#
# Each mutant runs against its own copy of lib/ (via `rspec -I`), so the
# working tree is never modified. Reports land in receipts/mutation/:
# report.json (machine) and report.md (score, per-file table, survivors).

require "etc"
require "fileutils"
require "json"
require "optparse"
require "tmpdir"
require "time"

module MutationTest
  ROOT = File.expand_path("..", __dir__)

  # Core scope: model, text formatter, linter, wire, parser, limits.
  DEFAULT_PATHS = [
    "lib/asciichem/parser.rb",
    "lib/asciichem/transform_rules.rb",
    "lib/asciichem/limits.rb",
    "lib/asciichem/ring_bonds.rb",
    "lib/asciichem/reaction_roles.rb",
    "lib/asciichem/wire_adapter.rb",
    "lib/asciichem/model/*.rb",
    "lib/asciichem/formatter/text.rb",
    "lib/asciichem/linter/*.rb"
  ].freeze

  # Data tables and external-engine bindings are not useful mutation
  # targets (no behaviour logic to preserve).
  ALWAYS_EXCLUDED = [
    "lib/asciichem/version.rb",
    "lib/asciichem/periodic_table.rb",
    "lib/asciichem/chemomer_lib.rb",
    "lib/asciichem/inchi/*",
    "lib/asciichem/rinchi/*"
  ].freeze

  Mutant = Struct.new(:file, :line, :column, :operator, :text, :mutated_line, keyword_init: true)

  # Generates line-level source mutants (operator replacement,
  # boolean/condition negation, literal flips) outside string literals
  # and comments; syntactically invalid mutants are dropped.
  module Generators
    OPERATORS = [
      ["==", "!=", /(?<![=!<>])==(?!=)/],
      ["!=", "==", /(?<![=!])!=(?!=)/],
      ["<", "<=", /(?<![<=>])<(?![=<])/],
      ["<=", "<", /(?<!<)<=(?!>)/],
      [">", ">=", /(?<![<=>-])>(?![=>])/],
      [">=", ">", /(?<!>)>=(?!=)/],
      ["&&", "||", /&&/],
      ["||", "&&", /\|\|/],
      ["and", "or", /\band\b/],
      ["or", "and", /\bor\b/],
      ["true", "false", /\btrue\b/],
      ["false", "true", /\bfalse\b/],
      ["if", "unless", /\bif\b/],
      ["unless", "if", /\bunless\b/],
      ["0", "1", /\b0\b/],
      ["1", "0", /\b1\b/]
    ].freeze

    QUOTES = ['"', "'"].freeze

    module_function

    # Marks characters that are Ruby code: inside '...' / "..." strings
    # (with backslash escapes) and after a comment "#" are masked false.
    def code_mask(line)
      mask = Array.new(line.length, true)
      quote = nil
      escaped = false
      line.each_char.with_index do |char, i|
        if quote
          mask[i] = false
          quote, escaped = step_quote(char, quote, escaped)
        elsif QUOTES.include?(char)
          quote = char
          mask[i] = false
        elsif char == "#"
          (i...line.length).each { |j| mask[j] = false }
          break
        end
      end
      mask
    end

    def step_quote(char, quote, escaped)
      return [quote, false] if escaped
      return [quote, true] if char == "\\"

      [char == quote ? nil : quote, false]
    end

    def mutants_for_source(file, source)
      lines = source.lines
      lines.each_with_index.flat_map do |line, idx|
        line_mutants(file, line, idx + 1)
      end
    end

    def line_mutants(file, line, line_no)
      stripped = line.chomp
      return [] if stripped.strip.empty? || stripped.lstrip.start_with?("#")

      mask = code_mask(stripped)
      OPERATORS.flat_map { |from, to, pattern| operator_mutants(file, line_no, stripped, mask, from, to, pattern) }
    end

    def operator_mutants(file, line_no, line, mask, from, to, pattern)
      line.to_enum(:scan, pattern).filter_map do
        match = Regexp.last_match
        start = match.begin(0)
        next unless mask[start]

        mutated = line[0...start] + to + line[(start + match[0].length)..]
        Mutant.new(file: file, line: line_no, column: start + 1, operator: "#{from}->#{to}",
                   text: line.strip, mutated_line: mutated)
      end
    end

    def syntax_ok?(lines, mutant)
      mutated = lines.dup
      mutated[mutant.line - 1] = "#{mutant.mutated_line}\n"
      RubyVM::InstructionSequence.compile(mutated.join, mutant.file)
      true
    rescue SyntaxError
      false
    end
  end

  # Maps a lib file to the spec target(s) that exercise it.
  module Targets
    EXPLICIT = {
      "lib/asciichem/ring_bonds.rb" => ["spec/asciichem/ring_closures_spec.rb"],
      "lib/asciichem/transform_rules.rb" => ["spec/asciichem/parser_spec.rb",
                                             "spec/asciichem/beyond_formula_edges_spec.rb",
                                             "spec/asciichem/structure_reference_spec.rb",
                                             "spec/asciichem/model/"],
      "lib/asciichem/limits.rb" => ["spec/asciichem/limits_spec.rb"],
      "lib/asciichem/wire_adapter.rb" => ["spec/asciichem/wire_adapter_spec.rb",
                                          "spec/asciichem/mechanism_flows_spec.rb",
                                          "spec/asciichem/beyond_formula_edges_spec.rb"],
      "lib/asciichem/reaction_roles.rb" => ["spec/asciichem/reaction_roles_spec.rb"],
      "lib/asciichem/model/reaction.rb" => ["spec/asciichem/model/reaction_spec.rb",
                                            "spec/asciichem/model/reaction_conditions_spec.rb",
                                            "spec/asciichem/model/reaction_stoichiometry_spec.rb",
                                            "spec/asciichem/model/reaction_cascade_spec.rb"],
      "lib/asciichem/linter/unclosed_ring_check.rb" => ["spec/asciichem/linter/",
                                                        "spec/asciichem/ring_closures_spec.rb"],
      "lib/asciichem/model/molecule.rb" => ["spec/asciichem/model/molecule_spec.rb",
                                            "spec/asciichem/model/value_objects_spec.rb"]
    }.freeze

    module_function

    def targets_for(file)
      return EXPLICIT[file] if EXPLICIT.key?(file)

      rel = file.delete_prefix("lib/asciichem/")
      exact = "spec/asciichem/#{rel.sub(/\.rb\z/, "_spec.rb")}"
      return [exact] if File.exist?(full(exact))

      base = File.basename(rel, ".rb")
      root = "spec/asciichem/#{base}_spec.rb"
      return [root] if File.exist?(full(root))

      dir = File.dirname(rel)
      dir_spec = dir == "." ? nil : "spec/asciichem/#{dir}/"
      return [dir_spec] if dir_spec && Dir.exist?(full(dir_spec))

      nil
    end

    def full(path)
      File.join(ROOT, path)
    end
  end

  # Runs mutants in parallel worker threads; each worker mutates its own
  # temporary copy of lib/ and shells out to `rspec -I`.
  class Runner
    def initialize(workers:, timeout:)
      @workers = workers
      @timeout = timeout
      @queue = Queue.new
      @results = []
      @mutex = Mutex.new
    end

    def run(mutants, budget:)
      mutants.each { |m| @queue << m }
      threads = Array.new([@workers, mutants.length].min) { Thread.new { worker(budget) } }
      threads.each(&:join)
      @results.sort_by { |r| [r[:file], r[:line], r[:column], r[:operator]] }
    end

    private

    def worker(budget)
      deadline = monotonic + budget
      Dir.mktmpdir("mutation-lib-") do |tmp|
        lib = File.join(tmp, "lib")
        FileUtils.cp_r(File.join(MutationTest::ROOT, "lib"), lib)
        Engine.new(lib, @timeout).drain(@queue, deadline) { |result| record(result) }
      end
    end

    def record(result)
      @mutex.synchronize { @results << result }
    end

    def monotonic
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end

  # One worker's mutant application + rspec invocation.
  class Engine
    def initialize(lib, timeout)
      @lib = lib
      @timeout = timeout
      @log = File.join(File.dirname(lib), "rspec.log")
      @current_file = nil
      @original_lines = nil
    end

    def drain(queue, deadline)
      until queue.empty?
        break if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline

        mutant = begin
          queue.pop(true)
        rescue ThreadError
          nil
        end
        break unless mutant

        yield evaluate(mutant)
      end
    ensure
      restore_current
    end

    private

    def evaluate(mutant)
      targets = MutationTest::Targets.targets_for(mutant.file)
      return status(mutant, "no-targets", 0.0, nil) unless targets

      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      apply(mutant)
      outcome = invoke(targets)
      duration = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
      status(mutant, outcome, duration, targets)
    end

    def status(mutant, outcome, duration, targets)
      { file: mutant.file, line: mutant.line, column: mutant.column, operator: mutant.operator,
        text: mutant.text, mutated_line: mutant.mutated_line, status: outcome,
        duration_seconds: duration.round(2), targets: targets }
    end

    def apply(mutant)
      if @current_file != mutant.file
        restore_current
        @current_file = mutant.file
        @original_lines = File.readlines(abs(mutant.file))
      end
      lines = @original_lines.dup
      lines[mutant.line - 1] = "#{mutant.mutated_line}\n"
      File.write(lib_path(mutant.file), lines.join)
    end

    def restore_current
      return unless @current_file && @original_lines

      File.write(lib_path(@current_file), @original_lines.join)
    end

    def abs(file)
      File.join(MutationTest::ROOT, file)
    end

    def lib_path(file)
      File.join(@lib, file.delete_prefix("lib/"))
    end

    def invoke(targets)
      cmd = ["bundle", "exec", "rspec", "--format", "progress", "--no-color", "-I", @lib, *targets]
      pid = Process.spawn(*cmd, chdir: MutationTest::ROOT, pgroup: true, out: @log, err: @log)
      wait_for(pid)
    end

    def wait_for(pid)
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + @timeout
      loop do
        _, status = Process.waitpid2(pid, Process::WNOHANG)
        return status.success? ? "survived" : "killed" if status
        return kill(pid) if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline

        sleep 0.05
      end
    rescue Errno::ECHILD
      "error"
    end

    def kill(pid)
      Process.kill("-KILL", pid)
      Process.waitpid(pid)
      "timeout"
    rescue Errno::ESRCH, Errno::ECHILD
      "timeout"
    end
  end

  # Turns the result list into report.json + report.md.
  module Reports
    COUNTED = %w[killed survived timeout error].freeze

    module_function

    def write(dir, report)
      FileUtils.mkdir_p(dir)
      File.write(File.join(dir, "report.json"), "#{JSON.pretty_generate(report)}\n")
      File.write(File.join(dir, "report.md"), markdown(report))
    end

    def build(mutants:, generated:, syntax_skipped:, scope:, duration:)
      results = mutants
      counts = results.group_by { |m| m[:status] }.transform_values(&:length)
      scored = %w[killed survived timeout].sum { |s| counts.fetch(s, 0) }
      killed = counts.fetch("killed", 0)
      {
        generated: generated, syntax_skipped: syntax_skipped,
        evaluated: results.length, counts: counts,
        score: scored.zero? ? 0.0 : (killed.fdiv(scored) * 100).round(1),
        duration_seconds: duration.round(1), scope: scope, mutants: results
      }
    end

    def markdown(report)
      lines = header(report) + per_file(report) + survivors(report)
      "#{lines.join("\n")}\n"
    end

    def header(report)
      counts = report[:counts]
      scope = report[:scope]
      [
        "# Mutation test report",
        "",
        "- Generated: #{report[:generated]} mutants " \
        "(#{report[:syntax_skipped]} syntax-invalid skipped)",
        "- Evaluated: #{report[:evaluated]}",
        "- Killed: #{counts.fetch("killed", 0)} · Survived: #{counts.fetch("survived", 0)} · " \
        "Timeout: #{counts.fetch("timeout", 0)} · Error: #{counts.fetch("error", 0)} · " \
        "No targets: #{counts.fetch("no-targets", 0)}",
        "- **Mutation score: #{report[:score]}%** (killed / (killed + survived + timeout))",
        "- Scope: #{scope[:paths].join(", ")}",
        "- Seed: #{scope[:seed]} · limit: #{scope[:limit] || "none"} · budget: #{scope[:budget]}s · " \
        "duration: #{report[:duration_seconds]}s",
        ""
      ]
    end

    def per_file(report)
      rows = report[:mutants].group_by { |m| m[:file] }.map { |file, list| file_row(file, list) }
      lines = ["## Per file", "", "| File | Evaluated | Killed | Survived | Timeout | Score |",
               "|---|---|---|---|---|---|"]
      rows.sort_by { |r| [r[:score], r[:file]] }.each do |r|
        lines << "| `#{r[:file]}` | #{r[:evaluated]} | #{r[:killed]} | #{r[:survived]} | " \
                 "#{r[:timeout]} | #{r[:score]}% |"
      end
      lines << ""
    end

    def file_row(file, list)
      killed = list.count { |m| m[:status] == "killed" }
      survived = list.count { |m| m[:status] == "survived" }
      timeout = list.count { |m| m[:status] == "timeout" }
      scored = killed + survived + timeout
      { file: file, evaluated: list.length, killed: killed, survived: survived, timeout: timeout,
        score: scored.zero? ? 0.0 : (killed.fdiv(scored) * 100).round(1) }
    end

    def survivors(report)
      lines = ["## Surviving mutants", ""]
      survived = report[:mutants].select { |m| m[:status] == "survived" }
      if survived.empty?
        lines << "None."
      else
        survived.each { |m| lines << "- `#{m[:file]}:#{m[:line]}` `#{m[:operator]}` — `#{m[:text]}`" }
      end
      lines + ["", "## Timeouts / errors", ""] + timeouts(report)
    end

    def timeouts(report)
      odd = report[:mutants].select { |m| %w[timeout error no-targets].include?(m[:status]) }
      return ["None."] if odd.empty?

      odd.map { |m| "- `#{m[:file]}:#{m[:line]}` `#{m[:operator]}` — #{m[:status]} (#{m[:duration_seconds]}s)" }
    end
  end

  # Command line entry point.
  class CLI
    def self.run(argv)
      options = defaults
      parser(options).parse!(argv)
      new(options).run
    end

    def self.defaults
      { paths: DEFAULT_PATHS, limit: 120, budget: 900, timeout: 90,
        workers: [Etc.nprocessors, 8].min, seed: 1, out: File.join(ROOT, "receipts", "mutation") }
    end

    def self.parser(options)
      OptionParser.new do |o|
        o.banner = "Usage: bundle exec ruby scripts/mutation_test.rb [options]"
        o.on("--all", "Mutate all lib/asciichem/**/*.rb (minus data tables/bindings)") do
          options[:paths] = ["lib/asciichem/**/*.rb"]
        end
        o.on("--paths LIST", Array, "Comma-separated file globs (relative to repo root)") { |v| options[:paths] = v }
        o.on("--limit N", Integer, "Max mutants per run (default 120; 0 = no limit)") { |v| options[:limit] = v.zero? ? nil : v }
        o.on("--budget SECONDS", Integer, "Wall-clock budget (default 900)") { |v| options[:budget] = v }
        o.on("--timeout SECONDS", Integer, "Per-mutant timeout (default 90)") { |v| options[:timeout] = v }
        o.on("--workers N", Integer, "Parallel workers (default nproc, max 8)") { |v| options[:workers] = v }
        o.on("--seed N", Integer, "Shuffle seed for sampling order (default 1)") { |v| options[:seed] = v }
        o.on("--out DIR", "Report directory (default receipts/mutation)") { |v| options[:out] = v }
      end
    end

    def initialize(options)
      @options = options
    end

    def run
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      mutants, skipped = generate
      selected = sample(mutants)
      results = Runner.new(workers: @options[:workers], timeout: @options[:timeout])
                      .run(selected, budget: @options[:budget])
      duration = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
      report = Reports.build(mutants: results, generated: mutants.length, syntax_skipped: skipped,
                             scope: scope, duration: duration)
      Reports.write(@options[:out], report)
      puts "mutation: #{report[:score]}% score — #{report[:counts].inspect} — " \
           "#{report[:duration_seconds]}s → #{@options[:out]}/report.md"
      report
    end

    private

    def scope
      @options.slice(:paths, :seed, :limit, :budget)
    end

    def expanded_files
      included = @options[:paths].flat_map { |p| Dir.glob(File.join(ROOT, p)) }
      excluded = ALWAYS_EXCLUDED.flat_map { |p| Dir.glob(File.join(ROOT, p)) }
      included.uniq.sort - excluded
    end

    def generate
      skipped = 0
      mutants = expanded_files.flat_map do |path|
        file = path.delete_prefix("#{ROOT}/")
        lines = File.readlines(path)
        valid, invalid = Generators.mutants_for_source(file, lines.join)
                                   .partition { |m| Generators.syntax_ok?(lines, m) }
        skipped += invalid.length
        valid
      end
      [mutants, skipped]
    end

    def sample(mutants)
      shuffled = mutants.shuffle(random: Random.new(@options[:seed]))
      interleaved = interleave(shuffled)
      @options[:limit] ? interleaved.first(@options[:limit]) : interleaved
    end

    # Round-robin across files so a limited run samples every file.
    def interleave(mutants)
      by_file = mutants.group_by(&:file)
      out = []
      loop do
        lists = by_file.values.reject(&:empty?)
        break if lists.empty?

        lists.each { |list| out << list.shift }
        by_file.delete_if { |_, v| v.empty? }
      end
      out
    end
  end
end

MutationTest::CLI.run(ARGV) if $PROGRAM_NAME == __FILE__

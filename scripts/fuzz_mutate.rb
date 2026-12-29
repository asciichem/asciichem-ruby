#!/usr/bin/env ruby
# frozen_string_literal: true

# Nightly mutation fuzz (#322): read the fuzz corpus lines, apply seeded
# random mutations, and assert every mutant either parses or raises
# AsciiChem::ParseError — any other exception class is a bug (the grammar
# should fail loudly, not crash with a NameError or similar).
#
#   FUZZ_ITERATIONS=2000 bundle exec ruby scripts/fuzz_mutate.rb
#
# FUZZ_SEED pins the run; the seed is printed either way so a failure
# reproduces exactly.

require "asciichem"

CORPUS_GLOB = File.expand_path("../spec/fuzz/corpus/*.asciichem", __dir__)

MUTATION_ALPHABET = ((32..126).map(&:chr) + ["\t", "é", "→", "°"]).freeze

def corpus_lines
  Dir.glob(CORPUS_GLOB).flat_map { |file| File.readlines(file, chomp: true) }
     .reject { |line| line.strip.empty? }
end

def mutate(rng, line)
  mutated = line.dup
  rng.rand(1..3).times do
    case rng.rand(4)
    when 0
      mutated.insert(rng.rand(0..mutated.length), MUTATION_ALPHABET.sample(random: rng))
    when 1
      mutated.slice!(rng.rand(mutated.length)) unless mutated.empty?
    when 2
      mutated[rng.rand(mutated.length)] = MUTATION_ALPHABET.sample(random: rng) unless mutated.empty?
    when 3
      mutated = mutated[0, rng.rand(0..mutated.length)] || ""
    end
  end
  mutated
end

iterations = Integer(ENV.fetch("FUZZ_ITERATIONS", "500"))
seed = ENV["FUZZ_SEED"] ? Integer(ENV["FUZZ_SEED"]) : Random.new_seed
rng = Random.new(seed)
lines = corpus_lines
abort("fuzz_mutate: empty corpus (#{CORPUS_GLOB})") if lines.empty?

failures = 0
iterations.times do |index|
  input = mutate(rng, lines.sample(random: rng))
  begin
    AsciiChem.parse(input)
  rescue AsciiChem::ParseError
    # Clean rejection: acceptable.
  rescue StandardError => e
    failures += 1
    warn "mutant #{index} raised #{e.class} (seed #{seed}): #{input.inspect}"
    warn e.backtrace&.first(3)&.join("\n")
  end
end
puts "fuzz_mutate: #{iterations} mutants, seed #{seed}, #{failures} failures"
exit(failures.zero? ? 0 : 1)

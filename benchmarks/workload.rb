#!/usr/bin/env ruby
# frozen_string_literal: true

# Shared-workload benchmark (benchmark contract v1): reads the
# vendored benchmarks/workload.json (byte-identical with
# asciichem-tests/benchmarks/workload.json), checks every input's
# canonical Text output, and measures parse and parse + to_text.
#
# The benchmark workflow runs this on a clean runner and uploads the
# asciichem-benchmark/v1 JSON artifact; the numbers feed the site's
# performance guide.
#
# Run manually:
#   bundle exec ruby benchmarks/workload.rb
#
# Environment:
#   BENCH_WORKLOAD  workload JSON path (default benchmarks/workload.json)
#   BENCH_SECONDS   total timing budget per suite (default 2)
#   BENCH_SAMPLES   timed samples per input (default 5)
#   BENCH_JSON      write the asciichem-benchmark/v1 result to this path

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "asciichem"
require "json"
require "rbconfig"
require "time"

WORKLOAD_PATH = ENV.fetch("BENCH_WORKLOAD",
                          File.expand_path("workload.json", __dir__))
BUDGET = Float(ENV.fetch("BENCH_SECONDS", "2"))
SAMPLES = Integer(ENV.fetch("BENCH_SAMPLES", "5"))

def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)

def cpu_model
  if File.readable?("/proc/cpuinfo")
    line = File.foreach("/proc/cpuinfo").find { |row| row.start_with?("model name") }
    return line.split(":", 2)[1].strip if line
  end
  RbConfig::CONFIG["host_cpu"] || RUBY_PLATFORM
rescue StandardError
  RbConfig::CONFIG["host_cpu"] || RUBY_PLATFORM
end

def round3(value) = value.round(3)

def stats(samples_us)
  sorted = samples_us.sort
  n = sorted.length
  mean = samples_us.sum / n.to_f
  median = n.odd? ? sorted[n / 2] : ((sorted[(n / 2) - 1] + sorted[n / 2]) / 2.0)
  variance = samples_us.sum { |value| (value - mean)**2 } / n
  {
    samplesUs: samples_us.map { |value| round3(value) },
    meanUs: round3(mean),
    medianUs: round3(median),
    minUs: round3(sorted.first),
    maxUs: round3(sorted.last),
    stdevUs: round3(Math.sqrt(variance))
  }
end

def measure_suite(name, inputs, budget, samples)
  slot = budget / (samples * inputs.length).to_f
  raise "BENCH_SECONDS too small: sample slot #{slot} s" unless slot.positive?

  per_input = inputs.to_h { |input| [input["id"], []] }
  samples.times do
    inputs.each do |input|
      source = input["source"]
      iterations = 0
      started = clock
      elapsed = 0.0
      while elapsed < slot
        yield source
        iterations += 1
        elapsed = clock - started
      end
      per_input[input["id"]] << (elapsed / iterations * 1_000_000)
    end
  end

  entries = inputs.map do |input|
    { id: input["id"], source: input["source"] }
      .merge(stats(per_input[input["id"]]))
  end
  per_input_us = entries.sum { |entry| entry[:medianUs] } / entries.length.to_f
  {
    name: name,
    inputs: entries,
    perInputUs: round3(per_input_us),
    inputsPerSecond: per_input_us.zero? ? 0.0 : round3(1_000_000.0 / per_input_us)
  }
end

workload = JSON.parse(File.read(WORKLOAD_PATH))
inputs = workload.fetch("inputs")
abort "benchmark workload #{WORKLOAD_PATH} has no inputs" if inputs.empty?

# Warm-up and correctness gate: every input must parse and its canonical
# Text output must match the shared workload's expectedText.
inputs.each do |input|
  source = input.fetch("source")
  actual = AsciiChem.parse(source).to_text
  unless actual == input.fetch("expectedText")
    abort "benchmark correctness gate failed for #{input['id']}: " \
          "expected #{input['expectedText'].inspect}, got #{actual.inspect}"
  end
  AsciiChem.parse(source)
end

puts "AsciiChem #{AsciiChem::VERSION} — Ruby #{RUBY_VERSION} #{RUBY_PLATFORM} — " \
     "workload #{workload['id']} (#{inputs.length} inputs), " \
     "#{BUDGET} s/suite, #{SAMPLES} samples"

parse_suite = measure_suite("parse", inputs, BUDGET, SAMPLES) do |source|
  AsciiChem.parse(source)
end
round_trip_suite = measure_suite("round-trip", inputs, BUDGET, SAMPLES) do |source|
  AsciiChem.parse(source).to_text
end

[parse_suite, round_trip_suite].each do |suite|
  puts "#{suite[:name]}:"
  suite[:inputs].each do |entry|
    puts format(
      "  %<id>-24s %<median>7.1f µs median (min %<min>.1f, max %<max>.1f, sd %<sd>.1f)",
      id: entry[:id], median: entry[:medianUs], min: entry[:minUs],
      max: entry[:maxUs], sd: entry[:stdevUs]
    )
  end
  puts format("%<name>-12s %<per>7.1f µs/input (%<ops>.0f inputs/s)",
              name: "#{suite[:name]}:", per: suite[:perInputUs],
              ops: suite[:inputsPerSecond])
end

result = {
  schema: "asciichem-benchmark/v1",
  implementation: "asciichem-ruby",
  version: AsciiChem::VERSION,
  runtime: "Ruby #{RUBY_VERSION} (#{RUBY_PLATFORM})",
  platform: RUBY_PLATFORM,
  cpu: cpu_model,
  timestamp: Time.now.utc.iso8601,
  commit: ENV.fetch("GITHUB_SHA", ""),
  workload: { id: workload.fetch("id"), schema: workload.fetch("schema") },
  budgetSeconds: BUDGET,
  samples: SAMPLES,
  suites: [parse_suite, round_trip_suite]
}
json_path = ENV.fetch("BENCH_JSON", nil)
File.write(json_path, "#{JSON.pretty_generate(result)}\n") if json_path && !json_path.empty?

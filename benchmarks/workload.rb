#!/usr/bin/env ruby
# frozen_string_literal: true

# Shared-workload benchmark (#185): the ten inputs every runtime's
# benchmark pins (benchmarks/README.md). Measures parse and
# parse + to_text over fixed time budgets, so a fast and a slow engine
# both get stable per-input numbers. The benchmark workflow runs this
# on a clean runner; the numbers feed the site's performance guide.
#
# Run manually:
#   bundle exec ruby benchmarks/workload.rb
#
# BENCH_SECONDS (default 2) sets the time budget per suite.

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "asciichem"

WORKLOAD = [
  "H_2O",
  "Ca^2+",
  "SO_4^2-",
  "(R)-CH_3CH(OH)COOH",
  "2H_2 + O_2 -> 2H_2O",
  "N_2 + 3H_2 <=>[Fe][400C] 2NH_3",
  "C1-C-C-C-C-C1",
  "CH_3-CH_2-OH",
  "^14C @name(\"carbon-14\") @cas(\"14104-86-4\")",
  "A ->[heat] B ->[cool] C"
].freeze

BUDGET = Float(ENV.fetch("BENCH_SECONDS", "2"))

def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)

def measure(label, budget, &)
  WORKLOAD.each(&) # warm-up + correctness gate
  iterations = 0
  started = clock
  elapsed = 0.0
  while elapsed < budget
    WORKLOAD.each(&)
    iterations += 1
    elapsed = clock - started
  end
  per_input = elapsed / (iterations * WORKLOAD.size)
  puts format("%<label>-12s %<iterations>6d batches of 10 in %<elapsed>5.2f s → " \
              "%<per_input>7.1f µs/input (%<ops>.0f inputs/s)",
              label: "#{label}:", iterations: iterations, elapsed: elapsed,
              per_input: per_input * 1_000_000, ops: 1 / per_input)
end

puts "AsciiChem #{AsciiChem::VERSION} — Ruby #{RUBY_VERSION} #{RUBY_PLATFORM} — " \
     "shared workload (#{WORKLOAD.size} inputs), #{BUDGET} s per suite"
measure("parse", BUDGET) { |source| AsciiChem.parse(source) }
measure("round-trip", BUDGET) { |source| AsciiChem.parse(source).to_text }

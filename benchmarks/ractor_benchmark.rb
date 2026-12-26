#!/usr/bin/env ruby
# frozen_string_literal: true

# Ractor scaling benchmark (#312): parse the same input set on the main
# Ractor and across N worker Ractors, and print the wall time and the
# speedup against the sequential run.
#
# Run manually:
#   bundle exec ruby benchmarks/ractor_benchmark.rb [iterations]
#
# The warm-up (AsciiChem.warm_for_ractors!) is timed separately. It is
# required before any worker spawns: it publishes the global content
# from the main Ractor and resolves every lazily loaded constant — an
# autoload entry registered on the main Ractor is not visible in a
# worker on any of Ruby 3.3–4.1 (UnsafeError on 3.3, NameError on 3.4+).

require "etc"
$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "asciichem"

ITERATIONS = (ARGV[0] || 200).to_i
INPUTS = [
  "H_2O",
  "SO_4^2-",
  "Ca(OH)_2",
  "2H_2 + O_2 <=>[Fe][400C] 2H_2O",
  "N_2 + 3H_2 <=>[Fe][400°C] 2NH_3",
  "1s^2 2s^2 2p^6 3s^2 3p^6 4s^2 3d^10",
  "H-O-H=O#H",
  "crystal[NaCl](a=5.64,b=5.64,c=5.64,alpha=90,beta=90,gamma=90,sg=Fm-3m){Na@f(0,0,0) Cl@f(0.5,0.5,0.5)}",
  "A -> B -> C -> D",
  "^14C"
].freeze

def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)

def ractor_result(ractor)
  ractor.respond_to?(:value) ? ractor.value : ractor.take
end

started = clock
AsciiChem.warm_for_ractors!(embedded_math: false)
puts format("Ruby %<ruby>s, %<cores>d cores — warm_for_ractors!: %<seconds>.2fs",
            ruby: RUBY_VERSION, cores: Etc.nprocessors, seconds: clock - started)

work = Array.new(ITERATIONS) { |index| INPUTS[index % INPUTS.size] }
started = clock
work.each { |text| AsciiChem.parse(text).to_text }
sequential = clock - started

puts "workers                     wall   speedup"
puts format("%<label>-22s %<wall>8.3fs %<speedup>8.2fx",
            label: "main Ractor", wall: sequential, speedup: 1.0)

[2, 4, 8].select { |count| count <= Etc.nprocessors }.each do |count|
  chunks = Ractor.make_shareable(work.each_slice((work.size + count - 1) / count).to_a)
  started = clock
  ractors = chunks.map do |chunk|
    Ractor.new(chunk) do |slice|
      slice.each { |text| AsciiChem.parse(text).to_text }
    end
  end
  ractors.each { |ractor| ractor_result(ractor) }
  wall = clock - started
  puts format("%<label>-22s %<wall>8.3fs %<speedup>8.2fx",
              label: "#{count} Ractors", wall: wall, speedup: sequential / wall)
end

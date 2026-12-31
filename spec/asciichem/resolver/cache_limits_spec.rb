# frozen_string_literal: true

require "spec_helper"
require "asciichem/resolver"
require "tmpdir"

RSpec.describe AsciiChem::Resolver::Cache do
  let(:dir) { Dir.mktmpdir("asciichem-cache-limits") }
  let(:cache) { described_class.new(dir: dir) }

  after { FileUtils.remove_entry(dir) }

  it "writes and reads an entry within the ceiling" do
    key = cache.key_for("pubchem", "name", "water")
    substance = AsciiChem::Resolver::Substance.new(preferred_name: "water")
    cache.write(key, substance)
    expect(cache.read(key).preferred_name).to eq("water")
  end

  it "treats an oversized cache file as a miss" do
    key = cache.key_for("pubchem", "name", "water")
    File.write(File.join(dir, "#{key}.json"), " " * (AsciiChem::Limits::MAX_RESPONSE_BYTES + 1))
    expect(cache.read(key)).to be_nil
  end

  it "skips writing an entry that exceeds the response ceiling" do
    huge = AsciiChem::Resolver::Substance.new(
      preferred_name: "x" * (AsciiChem::Limits::MAX_RESPONSE_BYTES + 1)
    )
    key = cache.key_for("pubchem", "name", "huge")
    cache.write(key, huge)
    expect(File.exist?(File.join(dir, "#{key}.json"))).to be(false)
  end
end

# frozen_string_literal: true

require "spec_helper"
require "tmpdir"
require "asciichem/resolver"

RSpec.describe AsciiChem::Resolver::Wikidata do
  let(:fixture) { File.read(File.expand_path("../../fixtures/resolver/wikidata/aspirin.json", __dir__)) }
  let(:adapter) { described_class.new }
  let(:cache) { AsciiChem::Resolver::Cache.new(dir: File.join(Dir.tmpdir, "asciichem-wikidata-#{rand(1e9)}")) }

  def recorded_fetch(body)
    Struct.new(:body) do
      def get(_url, _headers = {}) = body
    end.new(body)
  end

  it "registers itself as the wikidata source" do
    expect(AsciiChem::Resolver.adapters).to include("wikidata" => described_class)
  end

  it "supports the documented identifier conventions" do
    %w[name cas inchi inchikey smiles canonical-smiles].each do |convention|
      expect(adapter.supports?(convention)).to be(true), convention
    end
  end

  it "resolves aspirin by InChIKey from the recorded SPARQL response" do
    substance = adapter.resolve(value: "BSYNRYMUTXBXSQ-UHFFFAOYSA-N", convention: "inchikey",
                                fetch: recorded_fetch(fixture), cache: cache)
    expect(substance.preferred_name).to eq("aspirin")
    expect(substance.identifier_value("wikidata-qid")).to eq("Q18216")
    expect(substance.identifier_value("cas")).to eq("50-78-2")
    expect(substance.identifier_value("inchikey")).to eq("BSYNRYMUTXBXSQ-UHFFFAOYSA-N")
    expect(substance.identifier_value("canonical-smiles")).to eq("CC(=O)OC1=CC=CC=C1C(=O)O")
    expect(substance.structure).to be_a(AsciiChem::Model::Molecule)
  end

  it "carries CC0 provenance with the licence attribution" do
    substance = adapter.resolve(value: "BSYNRYMUTXBXSQ-UHFFFAOYSA-N", convention: "inchikey",
                                fetch: recorded_fetch(fixture), cache: cache)
    provenance = substance.identifiers.first.provenance
    expect(provenance.source).to eq("wikidata")
    expect(provenance.attribution).to eq("Wikidata (CC0 1.0)")
    expect(provenance.retrieved_at).to match(/\A\d{4}-\d{2}-\d{2}T/)
  end

  it "builds a SPARQL URL per convention" do
    captured = []
    fetch = Struct.new(:captured) do
      def get(url, _headers = {})
        captured << url
        nil
      end
    end.new(captured)
    %w[name cas inchi inchikey smiles].each do |convention|
      adapter.resolve(value: "50-78-2", convention: convention, fetch: fetch, cache: cache)
    end
    expect(captured.length).to eq(5)
    expect(captured).to all(start_with("https://query.wikidata.org/sparql?format=json&query="))
    expect(captured[3]).to include("wdt%3AP235")
    expect(captured[0]).to include("rdfs%3Alabel")
  end

  it "returns nil for an empty result set" do
    empty = '{"results":{"bindings":[]}}'
    expect(adapter.resolve(value: "nonsense", convention: "name",
                           fetch: recorded_fetch(empty), cache: cache)).to be_nil
  end
end

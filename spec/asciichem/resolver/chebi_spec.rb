# frozen_string_literal: true

require "spec_helper"
require "tmpdir"
require "asciichem/resolver"

RSpec.describe AsciiChem::Resolver::Chebi do
  let(:fixture) { File.read(File.expand_path("../../fixtures/resolver/chebi/aspirin.json", __dir__)) }
  let(:adapter) { described_class.new }
  let(:cache) { AsciiChem::Resolver::Cache.new(dir: File.join(Dir.tmpdir, "asciichem-chebi-#{rand(1e9)}")) }

  def recorded_fetch(body)
    Struct.new(:body) do
      def get(_url, _headers = {}) = body
    end.new(body)
  end

  it "registers itself as the chebi source" do
    expect(AsciiChem::Resolver.adapters).to include("chebi" => described_class)
  end

  it "supports the documented identifier conventions" do
    %w[name cas inchi inchikey smiles canonical-smiles].each do |convention|
      expect(adapter.supports?(convention)).to be(true), convention
    end
  end

  it "resolves aspirin by InChIKey from the recorded search response" do
    substance = adapter.resolve(value: "BSYNRYMUTXBXSQ-UHFFFAOYSA-N", convention: "inchikey",
                                fetch: recorded_fetch(fixture), cache: cache)
    expect(substance.preferred_name).to eq("acetylsalicylic acid")
    expect(substance.formula).to eq("C9H8O4")
    expect(substance.molecular_weight).to eq(180.159)
    expect(substance.identifier_value("chebi")).to eq("CHEBI:15365")
    expect(substance.identifier_value("inchikey")).to eq("BSYNRYMUTXBXSQ-UHFFFAOYSA-N")
    expect(substance.identifier_value("canonical-smiles")).to eq("CC(=O)Oc1ccccc1C(=O)O")
    expect(substance.structure).to be_a(AsciiChem::Model::Molecule)
  end

  it "carries CC BY 4.0 provenance" do
    substance = adapter.resolve(value: "BSYNRYMUTXBXSQ-UHFFFAOYSA-N", convention: "inchikey",
                                fetch: recorded_fetch(fixture), cache: cache)
    provenance = substance.identifiers.first.provenance
    expect(provenance.source).to eq("chebi")
    expect(provenance.attribution).to eq("ChEBI (CC BY 4.0)")
  end

  it "builds the es_search URL with the escaped term" do
    captured = []
    fetch = Struct.new(:captured) do
      def get(url, _headers = {})
        captured << url
        nil
      end
    end.new(captured)
    adapter.resolve(value: "50-78-2", convention: "cas", fetch: fetch, cache: cache)
    expect(captured).to eq(["https://www.ebi.ac.uk/chebi/backend/api/public/es_search/?term=50-78-2"])
  end

  it "returns nil for an empty result set" do
    empty = '{"results":[]}'
    expect(adapter.resolve(value: "nonsense", convention: "name",
                           fetch: recorded_fetch(empty), cache: cache)).to be_nil
  end
end

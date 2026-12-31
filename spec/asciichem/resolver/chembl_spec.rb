# frozen_string_literal: true

require "spec_helper"
require "tmpdir"
require "asciichem/resolver"

RSpec.describe AsciiChem::Resolver::Chembl do
  let(:fixture) { File.read(File.expand_path("../../fixtures/resolver/chembl/aspirin.json", __dir__)) }
  let(:adapter) { described_class.new }
  let(:cache) { AsciiChem::Resolver::Cache.new(dir: File.join(Dir.tmpdir, "asciichem-chembl-#{rand(1e9)}")) }

  def recorded_fetch(body)
    Struct.new(:body) do
      def get(_url, _headers = {}) = body
    end.new(body)
  end

  it "registers itself as the chembl source" do
    expect(AsciiChem::Resolver.adapters).to include("chembl" => described_class)
  end

  it "supports the documented identifier conventions" do
    %w[name inchi inchikey smiles canonical-smiles].each do |convention|
      expect(adapter.supports?(convention)).to be(true), convention
    end
  end

  it "resolves aspirin by InChIKey from the recorded molecule response" do
    substance = adapter.resolve(value: "BSYNRYMUTXBXSQ-UHFFFAOYSA-N", convention: "inchikey",
                                fetch: recorded_fetch(fixture), cache: cache)
    expect(substance.preferred_name).to eq("ASPIRIN")
    expect(substance.formula).to eq("C9H8O4")
    expect(substance.molecular_weight).to eq(180.16)
    expect(substance.identifier_value("chembl")).to eq("CHEMBL25")
    expect(substance.identifier_value("inchikey")).to eq("BSYNRYMUTXBXSQ-UHFFFAOYSA-N")
    expect(substance.identifier_value("canonical-smiles")).to eq("CC(=O)Oc1ccccc1C(=O)O")
    expect(substance.structure).to be_a(AsciiChem::Model::Molecule)
  end

  it "carries CC BY-SA 3.0 provenance" do
    substance = adapter.resolve(value: "BSYNRYMUTXBXSQ-UHFFFAOYSA-N", convention: "inchikey",
                                fetch: recorded_fetch(fixture), cache: cache)
    provenance = substance.identifiers.first.provenance
    expect(provenance.source).to eq("chembl")
    expect(provenance.attribution).to eq("ChEMBL (CC BY-SA 3.0)")
  end

  it "builds the filtered molecule URL per convention" do
    captured = []
    fetch = Struct.new(:captured) do
      def get(url, _headers = {})
        captured << url
        nil
      end
    end.new(captured)
    adapter.resolve(value: "aspirin", convention: "name", fetch: fetch, cache: cache)
    adapter.resolve(value: "CC(=O)O", convention: "smiles", fetch: fetch, cache: cache)
    expect(captured[0]).to eq("https://www.ebi.ac.uk/chembl/api/data/molecule.json?pref_name__iexact=aspirin")
    expect(captured[1]).to include("molecule_structures__canonical_smiles__flexmatch=CC%28%3DO%29O")
  end

  it "returns nil for an empty molecule list" do
    empty = '{"molecules":[]}'
    expect(adapter.resolve(value: "nonsense", convention: "name",
                           fetch: recorded_fetch(empty), cache: cache)).to be_nil
  end
end

# frozen_string_literal: true

require "spec_helper"

# Ractor coverage for the two sides of the boundary: the published
# global content (resolver adapters, identifier validators, the PARG
# artifact path, the chemomer FFI module) read from a worker, and the
# per-Ractor context (the resolver cache default) built by it.
RSpec.describe "Ractor global content and context", if: defined?(Ractor) do
  # Resolve the autoload tree in the MAIN Ractor first (Ruby 3.3 forbids
  # autoload inside a non-main Ractor).
  before(:all) do
    AsciiChem.parse("H_2O")
    [AsciiChem::Resolver, AsciiChem::Identifiers,
     AsciiChem::Resolver::Cache, AsciiChem::Engine::PargEngine].map(&:name)
  end

  # Ruby 4.0 removed Ractor#take in favour of #value.
  def ractor_result(ractor)
    ractor.respond_to?(:value) ? ractor.value : ractor.take
  end

  it "looks up a resolver adapter in a Ractor" do
    r = Ractor.new { AsciiChem::Resolver["pubchem"].name }
    expect(ractor_result(r)).to eq("AsciiChem::Resolver::PubChem")
  end

  it "validates an identifier in a Ractor" do
    r = Ractor.new { AsciiChem::Identifiers.valid?("cas", "50-78-2") }
    expect(ractor_result(r)).to be(true)
  end

  it "builds the resolver cache default in a Ractor" do
    r = Ractor.new { AsciiChem::Resolver::Cache.default.class.name }
    expect(ractor_result(r)).to eq("AsciiChem::Resolver::Cache")
  end

  it "reads the PARG artifact path in a Ractor" do
    r = Ractor.new { AsciiChem::Engine::PargEngine::ARTIFACT_PATH.end_with?("asciichem.json") }
    expect(ractor_result(r)).to be(true)
  end

  chemomer_lib = begin
    AsciiChem::ChemomerLib.resolve
  rescue StandardError
    nil
  end

  it "derives identity through the shared FFI binding in a Ractor", if: chemomer_lib do
    engine = AsciiChem::Inchi::NativeEngine.new(lib: chemomer_lib)
    molfile = AsciiChem::Molfile.write(AsciiChem.parse_smiles("CC(=O)O").nodes.first)
    expected = engine.identity_of_molfile(molfile).inchi
    r = Ractor.new(chemomer_lib, molfile) do |lib, mol|
      AsciiChem::Inchi::NativeEngine.new(lib: lib).identity_of_molfile(mol).inchi
    end
    expect(ractor_result(r)).to eq(expected)
  end
end

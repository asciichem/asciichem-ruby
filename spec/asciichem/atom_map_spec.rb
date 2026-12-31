# frozen_string_literal: true

require "spec_helper"

RSpec.describe "Atom maps (#348)" do
  describe "canonical text" do
    it "parses @map(n) onto Atom#atom_map and round-trips" do
      atom = AsciiChem.parse("C@map(1)").nodes.first.nodes.first
      expect(atom.atom_map).to eq("1")
      expect(AsciiChem.parse("C@map(1)").to_text).to eq("C@map(1)")
    end

    it "carries a map alongside charge and isotope" do
      formula = AsciiChem.parse("^14C@map(7)")
      atom = formula.nodes.first.nodes.first
      expect(atom.isotope).to eq("14")
      expect(atom.atom_map).to eq("7")
      expect(formula.to_text).to eq("^14C@map(7)")
      expect(AsciiChem.parse("Fe^3+@map(12)").nodes.first.nodes.first.atom_map).to eq("12")
    end

    it "rejects an empty or non-numeric map" do
      expect { AsciiChem.parse("C@map()") }.to raise_error(AsciiChem::ParseError)
      expect { AsciiChem.parse("C@map(x)") }.to raise_error(AsciiChem::ParseError)
    end
  end

  describe "wire form" do
    it "emits atomMap and restores it from model JSON" do
      formula = AsciiChem.parse("C@map(1)-O")
      json = JSON.parse(formula.to_model_json)
      atom = json["nodes"].first["nodes"].first
      expect(atom["atomMap"]).to eq("1")
      expect(AsciiChem.from_model_json(formula.to_model_json).to_text).to eq("C@map(1)-O")
    end
  end

  describe "CML" do
    it "carries the map through aci:atomMap" do
      formula = AsciiChem.parse("C@map(1)-O")
      xml = formula.to_cml
      expect(xml).to include('aci:atomMap="1"')
      expect(AsciiChem::Cml.parse(xml).to_text).to eq("C@map(1)-O")
    end
  end

  describe "SMILES" do
    it "parses the bracket map :n onto Atom#atom_map" do
      molecule = AsciiChem.parse_smiles("[C:1]O").nodes.first
      atom = molecule.nodes.first
      expect(atom.atom_map).to eq("1")
      expect(atom.atom_map).to be_a(String)
    end

    it "writes the map back as :n with brackets" do
      expect(AsciiChem::Smiles.write(AsciiChem.parse_smiles("[C:1]O"))).to eq("[C:1]O")
      expect(AsciiChem::Smiles.write(AsciiChem.parse_smiles("[13CH4:9]"))).to eq("[13CH4:9]")
    end

    it "round-trips a mapped atom through the canonical text" do
      molecule = AsciiChem.parse_smiles("[C:1]O").nodes.first
      expect(molecule.to_text).to eq("C@map(1)-O")
      expect(AsciiChem::Smiles.write(AsciiChem.parse(molecule.to_text))).to eq("[C:1]O")
    end

    it "rejects a colon without a map number" do
      expect { AsciiChem.parse_smiles("[C:]") }
        .to raise_error(AsciiChem::ParseError, /atom-map number/)
    end
  end
end

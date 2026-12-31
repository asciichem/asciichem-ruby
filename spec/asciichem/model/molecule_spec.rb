# frozen_string_literal: true

require "spec_helper"

RSpec.describe AsciiChem::Model::Molecule do
  describe "#initialize" do
    it "holds nodes" do
      h = AsciiChem::Model::Atom.new(element: "H", subscript: "2")
      o = AsciiChem::Model::Atom.new(element: "O")
      mol = described_class.new(nodes: [h, o])
      expect(mol.nodes).to eq([h, o])
    end

    it "defaults coefficient to nil" do
      mol = described_class.new(nodes: [])
      expect(mol.coefficient).to be_nil
    end
  end

  describe "#==" do
    it "compares nodes and coefficient" do
      h = AsciiChem::Model::Atom.new(element: "H")
      a = described_class.new(nodes: [h], coefficient: "2")
      b = described_class.new(nodes: [h], coefficient: "2")
      expect(a).to eq(b)
    end
  end

  describe "#element_counts" do
    it "counts braced subscripts" do
      molecule = AsciiChem.parse("H_{2}O").nodes.first
      expect(molecule.element_counts).to eq("H" => 2, "O" => 1)
      expect(molecule.atom_count).to eq(3)
      expect(molecule.hill_formula).to eq("H2O")
    end

    it "applies the stoichiometric coefficient unless asked not to" do
      molecule = AsciiChem.parse("2H_2O").nodes.first
      expect(molecule.element_counts).to eq("H" => 4, "O" => 2)
      expect(molecule.element_counts(with_coefficient: false)).to eq("H" => 2, "O" => 1)
    end
  end

  describe "#atom_count" do
    it "counts atoms through a multiplied group" do
      expect(AsciiChem.parse("Ca(OH)_2").nodes.first.atom_count).to eq(5)
    end

    it "counts atoms in a group without a multiplicity" do
      expect(AsciiChem.parse("Ca(OH)").nodes.first.atom_count).to eq(3)
    end
  end

  describe "#formula_weight" do
    it "sums atomic masses over the composition" do
      expect(AsciiChem.parse("H_2O").nodes.first.formula_weight).to be_within(0.001).of(18.015)
    end

    it "applies the stoichiometric coefficient" do
      expect(AsciiChem.parse("2H_2O").nodes.first.formula_weight).to be_within(0.001).of(36.03)
    end

    it "returns nil when an element has no atomic mass data" do
      expect(AsciiChem.parse("Xx_2").nodes.first.formula_weight).to be_nil
    end
  end
end

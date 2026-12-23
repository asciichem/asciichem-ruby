# frozen_string_literal: true

require "spec_helper"

RSpec.describe AsciiChem::Model::Formula do
  describe "#initialize" do
    it "defaults to an empty node list" do
      expect(described_class.new.nodes).to eq([])
    end
  end

  describe "#<<" do
    it "appends a node and returns self" do
      formula = described_class.new
      atom = AsciiChem::Model::Atom.new(element: "H")
      result = formula << atom
      expect(result).to be(formula)
      expect(formula.nodes).to eq([atom])
    end
  end

  describe "#to_s" do
    it "renders the diagnostic form of a parsed formula" do
      text = AsciiChem.parse("H2O").to_s
      expect(text).to start_with("Formula[")
      expect(text).to include("Molecule[")
    end

    it "renders a reaction node" do
      expect(AsciiChem.parse("A -> B").to_s).to include("Reaction(")
    end
  end
end

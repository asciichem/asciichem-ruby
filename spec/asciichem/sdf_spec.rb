# frozen_string_literal: true

require "spec_helper"

RSpec.describe "SDF multi-record interchange (#348)" do
  let(:ethanol) { AsciiChem.parse_smiles("CCO") }
  let(:benzene) { AsciiChem.parse_smiles("c1ccccc1") }

  describe ".write_sdf" do
    it "writes one molblock record per structure, each ended by $$$$" do
      sdf = AsciiChem.write_sdf([ethanol, benzene])
      expect(sdf.scan(/^\$\$\$\$$/).length).to eq(2)
      expect(sdf).to start_with("\n  AsciiChem\n")
      expect(sdf).to end_with("M  END\n$$$$\n")
      expect(sdf).to include("V2000")
    end

    it "accepts a single molecule, a formula, and a formula array" do
      expect(AsciiChem.write_sdf(ethanol).scan(/^\$\$\$\$$/).length).to eq(1)
      expected = AsciiChem.write_sdf(ethanol)
      expect(AsciiChem.write_sdf(AsciiChem.parse_smiles("CCO"))).to eq(expected)
      formula = AsciiChem::Model::Formula.new(nodes: [ethanol.nodes.first])
      expect(AsciiChem.write_sdf(formula)).to eq(expected)
      expect(AsciiChem.write_sdf([formula])).to eq(expected)
    end

    it "raises for input with no SDF form" do
      expect { AsciiChem.write_sdf([]) }.to raise_error(AsciiChem::ParseError, /at least one/)
      expect { AsciiChem.write_sdf(AsciiChem.parse("H_2O -> H_2O")) }
        .to raise_error(AsciiChem::ParseError, /molecules only|no SDF form/)
    end
  end

  describe ".parse_sdf" do
    it "parses every record into a Formula holding one Molecule" do
      sdf = AsciiChem.write_sdf([ethanol, benzene])
      formulas = AsciiChem.parse_sdf(sdf)
      expect(formulas.length).to eq(2)
      expect(formulas).to all(be_a(AsciiChem::Model::Formula))
      expect(formulas.map { |f| f.nodes.first.class })
        .to all(eq(AsciiChem::Model::Molecule))
      expect(formulas.map { |f| f.nodes.first.nodes.grep(AsciiChem::Model::Atom).map(&:element) })
        .to eq([%w[C C O], %w[C C C C C C]])
    end

    it "round-trips the canonical SDF bytes" do
      sdf = AsciiChem.write_sdf([ethanol, benzene])
      expect(AsciiChem.write_sdf(AsciiChem.parse_sdf(sdf))).to eq(sdf)
    end

    it "parses a final record without a trailing delimiter and skips blank records" do
      block = AsciiChem.write_sdf(ethanol).sub(/\$\$\$$\n\z/, "")
      formulas = AsciiChem.parse_sdf("#{block}$$$$\n\n$$$$\n")
      expect(formulas.length).to eq(1)
    end

    it "raises for a malformed record" do
      expect { AsciiChem.parse_sdf("not a molfile\n") }
        .to raise_error(AsciiChem::ParseError)
    end
  end
end

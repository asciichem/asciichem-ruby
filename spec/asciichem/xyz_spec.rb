# frozen_string_literal: true

require "spec_helper"

RSpec.describe "XYZ coordinate interchange (#348)" do
  let(:water) do
    "3\nwater\nO 0.0 0.0 0.1173\nH 0.0 0.7572 -0.4692\nH 0.0 -0.7572 -0.4692\n"
  end
  let(:canonical_water) do
    "3\n\nO 0.000000 0.000000 0.117300\nH 0.000000 0.757200 -0.469200\n" \
      "H 0.000000 -0.757200 -0.469200\n"
  end

  describe ".parse_xyz" do
    it "parses atoms with x2/y2/z2 coordinates and no bonds" do
      formulas = AsciiChem.parse_xyz(water)
      expect(formulas.length).to eq(1)
      molecule = formulas.first.nodes.first
      expect(molecule).to be_a(AsciiChem::Model::Molecule)
      atoms = molecule.nodes
      expect(atoms.map(&:element)).to eq(%w[O H H])
      expect(atoms.map { |a| [a.x2, a.y2, a.z2] })
        .to eq([[0.0, 0.0, 0.1173], [0.0, 0.7572, -0.4692], [0.0, -0.7572, -0.4692]])
      expect(atoms.grep(AsciiChem::Model::Bond)).to be_empty
    end

    it "parses multiple concatenated records" do
      source = "#{water}1\nmethane\nC 0.0 0.0 0.0\n"
      formulas = AsciiChem.parse_xyz(source)
      expect(formulas.length).to eq(2)
      expect(formulas.last.nodes.first.nodes.map(&:element)).to eq(["C"])
    end

    it "raises on malformed records" do
      expect { AsciiChem.parse_xyz("x\ncomment\n") }
        .to raise_error(AsciiChem::ParseError, /atom count/)
      expect { AsciiChem.parse_xyz("2\nno atoms\n") }
        .to raise_error(AsciiChem::ParseError, /comment line|expected 2 atom lines/)
      expect { AsciiChem.parse_xyz("1\ncomment\nC 0.0 0.0\n") }
        .to raise_error(AsciiChem::ParseError, /expected 'Element x y z'/)
      expect { AsciiChem.parse_xyz("1\ncomment\nC a b c\n") }
        .to raise_error(AsciiChem::ParseError, /not a number/)
      expect { AsciiChem.parse_xyz("1\ncomment\n9 0 0 0\n") }
        .to raise_error(AsciiChem::ParseError, /invalid element/)
    end
  end

  describe ".write_xyz" do
    it "writes the canonical record with a blank comment line and six decimals" do
      expect(AsciiChem.write_xyz(AsciiChem.parse_xyz(water))).to eq(canonical_water)
    end

    it "round-trips canonical XYZ bytes" do
      expect(AsciiChem.write_xyz(AsciiChem.parse_xyz(canonical_water))).to eq(canonical_water)
    end

    it "emits the caller's comment line" do
      out = AsciiChem.write_xyz(AsciiChem.parse_xyz(water), comment: "water")
      expect(out.lines[1]).to eq("water\n")
    end

    it "accepts a molecule, a formula, or an array of either" do
      formula = AsciiChem.parse_xyz(water).first
      molecule = formula.nodes.first
      expect(AsciiChem.write_xyz(molecule)).to eq(canonical_water)
      expect(AsciiChem.write_xyz(formula)).to eq(canonical_water)
      expect(AsciiChem.write_xyz([molecule, molecule]).scan(/^3\n/).length).to eq(2)
    end

    it "writes the origin for atoms without coordinates" do
      molecule = AsciiChem.parse_smiles("CCO").nodes.first
      out = AsciiChem.write_xyz(molecule)
      expect(out.lines.first).to eq("3\n")
      expect(out).to include("C 0.000000 0.000000 0.000000\n")
    end

    it "raises for input with no XYZ form" do
      expect { AsciiChem.write_xyz([]) }.to raise_error(AsciiChem::ParseError, /at least one/)
      expect { AsciiChem.write_xyz(AsciiChem.parse("H_2O -> H_2O")) }
        .to raise_error(AsciiChem::ParseError, /single molecule|no XYZ form/)
    end
  end
end

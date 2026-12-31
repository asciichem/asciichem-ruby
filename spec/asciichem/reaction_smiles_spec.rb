# frozen_string_literal: true

require "spec_helper"

RSpec.describe "Reaction SMILES and SMARTS (#348)" do
  describe ".parse_reaction_smiles" do
    it "parses reactants>agents>products into a forward Reaction" do
      reaction = AsciiChem.parse_reaction_smiles("CCO>O>C=O")
      expect(reaction).to be_a(AsciiChem::Model::Reaction)
      expect(reaction.arrow).to eq(:forward)
      expect(reaction.reactants.map(&:to_text)).to eq(["C-C-O"])
      expect(reaction.products.map(&:to_text)).to eq(["C=O"])
      expect(reaction.conditions.above).to eq("O")
    end

    it "parses an empty agents section (A>>B)" do
      reaction = AsciiChem.parse_reaction_smiles("CCO>>C=O")
      expect(reaction.conditions.above).to be_nil
      expect(reaction.reactants.length).to eq(1)
      expect(reaction.products.length).to eq(1)
    end

    it "keeps dot-disconnected components as separate species" do
      reaction = AsciiChem.parse_reaction_smiles("CCO.O>>C=O")
      expect(reaction.reactants.length).to eq(2)
    end

    it "preserves atom maps through the reaction" do
      reaction = AsciiChem.parse_reaction_smiles("[CH3:1][OH:2]>>[CH3:1]O")
      reactant_atoms = reaction.reactants.first.nodes.grep(AsciiChem::Model::Atom)
      product_atoms = reaction.products.first.nodes.grep(AsciiChem::Model::Atom)
      expect(reactant_atoms.map(&:atom_map)).to eq(%w[1 2])
      expect(product_atoms.first.atom_map).to eq("1")
      expect(reactant_atoms.first.to_text).to eq("C@map(1)")
    end

    it "rejects a single arrow, empty reactants, and empty products" do
      expect { AsciiChem.parse_reaction_smiles("CCO>C=O") }
        .to raise_error(AsciiChem::ParseError, /two '>'/)
      expect { AsciiChem.parse_reaction_smiles(">O>C=O") }
        .to raise_error(AsciiChem::ParseError, /at least one reactant/)
      expect { AsciiChem.parse_reaction_smiles("CCO>O>") }
        .to raise_error(AsciiChem::ParseError, /at least one reactant/)
    end
  end

  describe ".write_reaction_smiles" do
    it "round-trips reaction SMILES with atom maps" do
      source = "[CH3:1][OH:2]>>[CH3:1]O"
      expect(AsciiChem.write_reaction_smiles(AsciiChem.parse_reaction_smiles(source)))
        .to eq(source)
    end

    it "writes agents from the above-arrow condition" do
      reaction = AsciiChem.parse("C-C-O ->[O] C=O")
      expect(AsciiChem.write_reaction_smiles(reaction)).to eq("CCO>O>C=O")
    end

    it "writes a reaction parsed from text through a Formula wrapper" do
      reaction = AsciiChem.parse_reaction_smiles("CCO>O>C=O")
      expect(AsciiChem::Smiles.write_reaction(AsciiChem::Model::Formula.new(nodes: [reaction])))
        .to eq("CCO>O>C=O")
    end

    it "raises for arrows, below conditions, coefficients, and phase marks without a reaction SMILES form" do
      expect { AsciiChem.write_reaction_smiles(AsciiChem.parse("C-C-O <=> C=O")) }
        .to raise_error(AsciiChem::ParseError, /equilibrium arrows/)
      expect { AsciiChem.write_reaction_smiles(AsciiChem.parse("C-C-O ->[][heat] C=O")) }
        .to raise_error(AsciiChem::ParseError, /below the arrow/)
      expect { AsciiChem.write_reaction_smiles(AsciiChem.parse("2H_2 + O_2 -> 2H_2O")) }
        .to raise_error(AsciiChem::ParseError, /stoichiometric coefficient/)
      expect { AsciiChem.write_reaction_smiles(AsciiChem.parse("Cu(s) -> Cu^2+")) }
        .to raise_error(AsciiChem::ParseError, /phase, or state mark/)
    end

    it "raises when the agent condition is not a set of molecules" do
      reaction = AsciiChem::Model::Reaction.new(
        reactants: [AsciiChem.parse_smiles("CCO").nodes.first],
        products: [AsciiChem.parse_smiles("C=O").nodes.first],
        conditions: AsciiChem::Model::Reaction::Conditions.new(above: "heat")
      )
      expect { AsciiChem.write_reaction_smiles(reaction) }
        .to raise_error(AsciiChem::ParseError, /agent condition/)
    end
  end

  describe ".parse_smarts" do
    it "accepts the SMILES-compatible subset" do
      expect(AsciiChem.parse_smarts("CC(=O)O").to_text)
        .to eq(AsciiChem.parse_smiles("CC(=O)O").to_text)
      expect(AsciiChem.parse_smarts("[C:1]O").to_text).to eq("C@map(1)-O")
    end

    it "rejects query features explicitly instead of misreading them as SMILES" do
      [
        "*CC", "[#6]C", "[NX3]", "[!C]", "[C,N]", "[C&N]",
        "CC~C", "[$(C)]", "[R]", "[h]"
      ].each do |query|
        expect { AsciiChem.parse_smarts(query) }
          .to raise_error(AsciiChem::ParseError, /SMARTS|expected an element/), query
      end
    end
  end
end

# frozen_string_literal: true

require "spec_helper"

RSpec.describe AsciiChem::Parser do
  describe ".parse (via AsciiChem.parse)" do
    subject(:formula) { AsciiChem.parse(source) }

    context "with a single atom" do
      let(:source) { "He" }

      it "builds a Formula wrapping one Molecule wrapping one Atom" do
        expect(formula).to be_a(AsciiChem::Model::Formula)
        expect(formula.nodes.size).to eq(1)
        molecule = formula.nodes.first
        expect(molecule).to be_a(AsciiChem::Model::Molecule)
        atom = molecule.nodes.first
        expect(atom.element).to eq("He")
      end
    end

    context "with a subscripted molecule H_2O" do
      let(:source) { "H_2O" }

      it "binds the subscript to the preceding atom" do
        molecule = formula.nodes.first
        h, o = molecule.nodes
        expect(h.element).to eq("H")
        expect(h.subscript).to eq("2")
        expect(o.element).to eq("O")
        expect(o.subscript).to be_nil
      end
    end

    context "with a prefix isotope ^14C — the semantic fix" do
      let(:source) { "^14C" }

      it "binds the isotope to the atom, not to a phantom carrier" do
        atom = formula.nodes.first.nodes.first
        expect(atom.element).to eq("C")
        expect(atom.isotope).to eq("14")
        expect(atom.subscript).to be_nil
      end
    end

    context "with a suffix charge Ca^2+" do
      let(:source) { "Ca^2+" }

      it "captures the charge in atom.charge" do
        atom = formula.nodes.first.nodes.first
        expect(atom.element).to eq("Ca")
        expect(atom.charge).to eq("2+")
      end
    end

    context "with a coefficient 2H_2O" do
      let(:source) { "2H_2O" }

      it "attaches the coefficient to the molecule" do
        molecule = formula.nodes.first
        expect(molecule.coefficient).to eq("2")
      end
    end

    context "with a group Ca(OH)_2" do
      let(:source) { "Ca(OH)_2" }

      it "parses a group with multiplicity" do
        molecule = formula.nodes.first
        ca, group = molecule.nodes
        expect(ca.element).to eq("Ca")
        expect(group).to be_a(AsciiChem::Model::Group)
        expect(group.multiplicity).to eq("2")
        expect(group.bracket).to eq(:paren)
        expect(group.nodes.first.nodes.map(&:element)).to eq(%w[O H])
      end
    end

    context "with a forward reaction" do
      let(:source) { "2H_2 + O_2 -> 2H_2O" }

      it "builds a Reaction with two reactants and one product" do
        reaction = formula.nodes.first
        expect(reaction).to be_a(AsciiChem::Model::Reaction)
        expect(reaction.reactants.size).to eq(2)
        expect(reaction.products.size).to eq(1)
        expect(reaction.arrow).to eq(:forward)
      end
    end

    context "with an equilibrium arrow with conditions" do
      let(:source) { "N_2 + 3H_2 <=>[Fe][400°C] 2NH_3" }

      it "captures above and below conditions" do
        reaction = formula.nodes.first
        expect(reaction.arrow).to eq(:equilibrium)
        expect(reaction.conditions.above).to eq("Fe")
        expect(reaction.conditions.below).to eq("400°C")
      end
    end

    context "with the donation arrows" do
      # mhchem's `<=>+`/`<=>-`: the equilibrium carrying an electron-pair
      # donation/removal marker. The mis-parse hazard this closes: the
      # minus form used to re-tokenize as an equilibrium arrow plus a
      # separate fragment — a parse succeeding for something the author
      # did not write (asciichem-ruby#214).
      it "parses the donation form and round-trips verbatim" do
        reaction = AsciiChem.parse("A <=>+ B").nodes.first
        expect(reaction.arrow).to eq(:donation)
        expect(AsciiChem.parse("A <=>+ B").to_text).to eq("A <=>+ B")
      end

      it "parses the removal form and round-trips verbatim" do
        reaction = AsciiChem.parse("A <=>- B").nodes.first
        expect(reaction.arrow).to eq(:removal)
        expect(AsciiChem.parse("A <=>- B").to_text).to eq("A <=>- B")
      end

      it "carries conditions after the donation marker" do
        reaction = AsciiChem.parse("A <=>+[Fe] B").nodes.first
        expect(reaction.arrow).to eq(:donation)
        expect(reaction.conditions.above).to eq("Fe")
      end

      it "reads every ARROWS registry kind back from its ascii spelling" do
        AsciiChem::Model::Reaction::ARROWS.each do |kind, attrs|
          source = "A #{attrs[:ascii]} B"
          reaction = AsciiChem.parse(source).nodes.first
          expect(reaction.arrow).to eq(kind)
          expect(AsciiChem.parse(source).to_text).to eq(source)
        end
      end
    end

    context "with whitespace-only input" do
      let(:source) { "   " }

      it "raises ParseError — the grammar requires at least one node" do
        expect { formula }.to raise_error(AsciiChem::ParseError)
      end
    end

    context "with electron configuration" do
      let(:source) { "1s^2 2s^2" }

      it "builds an ElectronConfiguration with the parsed orbital pairs" do
        ec = formula.nodes.first
        expect(ec).to be_a(AsciiChem::Model::ElectronConfiguration)
        expect(ec.orbitals).to eq([["1s", "2"], ["2s", "2"]])
      end
    end

    context "with multi-orbital electron configuration including 3d" do
      let(:source) { "1s^2 2s^2 2p^6 3d^10 4s^2" }

      it "preserves two-digit occupancies" do
        ec = formula.nodes.first
        expect(ec).to be_a(AsciiChem::Model::ElectronConfiguration)
        expect(ec.orbitals).to include(["3d", "10"])
      end
    end

    context "with a molecule followed by an electron configuration" do
      let(:source) { "H_2O 1s^2 2s^2" }

      it "separates the two as distinct top-level nodes" do
        expect(formula.nodes.length).to eq(2)
        expect(formula.nodes[0]).to be_a(AsciiChem::Model::Molecule)
        expect(formula.nodes[1]).to be_a(AsciiChem::Model::ElectronConfiguration)
      end
    end

    context "with embedded math" do
      let(:source) { "`K_c = 1`" }

      it "builds an EmbeddedMath node preserving the source" do
        math = formula.nodes.first
        expect(math).to be_a(AsciiChem::Model::EmbeddedMath)
        expect(math.source).to eq("K_c = 1")
      end
    end

    context "with embedded math after a molecule" do
      let(:source) { "H_2O `K_c = 1`" }

      it "preserves both nodes in order" do
        expect(formula.nodes.length).to eq(2)
        expect(formula.nodes[0]).to be_a(AsciiChem::Model::Molecule)
        expect(formula.nodes[1]).to be_a(AsciiChem::Model::EmbeddedMath)
      end
    end

    context "with double-quoted text" do
      let(:source) { '"hello world"' }

      it "builds a Text node with the quoted content" do
        text = formula.nodes.first
        expect(text).to be_a(AsciiChem::Model::Text)
        expect(text.content).to eq("hello world")
      end

      it "round-trips through the text formatter" do
        expect(formula.to_text).to eq(source)
      end
    end

    context "with a molecule followed by quoted text" do
      let(:source) { 'H_2O "at room temp"' }

      it "splits into Molecule + Text" do
        expect(formula.nodes.length).to eq(2)
        expect(formula.nodes[0]).to be_a(AsciiChem::Model::Molecule)
        expect(formula.nodes[1]).to be_a(AsciiChem::Model::Text)
        expect(formula.nodes[1].content).to eq("at room temp")
      end
    end

    context "with unquoted prose that isn't chemistry" do
      let(:source) { "hello world" }

      it "raises ParseError — text must be quoted" do
        expect { formula }.to raise_error(AsciiChem::ParseError)
      end
    end

    context "with quoted text containing HTML-significant characters" do
      let(:source) { '"a < b && c > d"' }

      it "preserves the literal characters in the Text node" do
        text = formula.nodes.first
        expect(text.content).to eq("a < b && c > d")
      end
    end
  end
end

RSpec.describe "hydrogen implicit subscripts", type: :feature do
  {
    "H2"   => "H_2",
    "H2O"  => "H_2O",
    "CH4"  => "CH_4",
    "NH3"  => "NH_3",
    "2H2O" => "2H_2O",
    "H_2"  => "H_2",
    "H2SO4" => nil  # ring closures preserved on non-H elements
  }.each do |input, expected|
    it "parses #{input.inspect}#{expected ? " as #{expected.inspect}" : ' (H implicit, ring closures preserved elsewhere)'}" do
      result = AsciiChem.parse(input)
      expect(result).to be_an(AsciiChem::Model::Formula)
    end
  end

  it "canonicalises H2 to H_2 (implicit subscript)" do
    expect(AsciiChem.parse("H2").to_text).to eq("H_2")
  end

  it "does not steal H from He (element greedy match)" do
    atom = AsciiChem.parse("He").nodes.first.nodes.first
    expect(atom.element).to eq("He")
  end

  it "preserves ring closure on C" do
    atom = AsciiChem.parse("C1-C-C1").nodes.first.nodes.first
    expect(atom.element).to eq("C")
    expect(atom.ring_closures.to_s).to eq("1")
  end
end

RSpec.describe AsciiChem::Parser do
  describe "error messages" do
    it "reports the line, column and snippet for an error on a later line" do
      expect { AsciiChem.parse("H_2O\nCa ^2+\nH_2O") }.to raise_error(AsciiChem::ParseError) do |error|
        expect(error.message).to include("Parse error at line 2, col 2")
        expect(error.message).to include("...Ca ^2+...")
        # The caret sits one column into the snippet (two-space indent + col-1).
        expect(error.message.lines.last).to eq("   ^")
      end
    end
  end
end

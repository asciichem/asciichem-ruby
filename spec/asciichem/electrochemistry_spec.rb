# frozen_string_literal: true

require "spec_helper"

RSpec.describe "electrons, half-reactions, and electrochemical cells" do
  # Grammar v0.12.0 (asciichem-grammar#20): the free electron e^- as a
  # first-class species, half-reactions as ordinary reactions, and the
  # cell notation `anode | electrolyte || electrolyte | cathode`.

  describe "the free electron" do
    it "parses e^- as a first-class Electron node and round-trips" do
      node = AsciiChem.parse("e^-").nodes.first
      expect(node).to be_a(AsciiChem::Model::Electron)
      expect(node.charge).to eq("-")
      expect(node.coefficient).to be_nil
      expect(AsciiChem.parse("e^-").to_text).to eq("e^-")
    end

    it "accepts e^+ as the positive partner" do
      node = AsciiChem.parse("e^+").nodes.first
      expect(node.charge).to eq("+")
      expect(node.charge_value).to eq(1)
      expect(AsciiChem.parse("e^+").to_text).to eq("e^+")
    end

    it "carries a leading coefficient (2e^-)" do
      node = AsciiChem.parse("2e^-").nodes.first
      expect(node.coefficient).to eq("2")
      expect(node.stoichiometric_coefficient).to eq(2)
      expect(AsciiChem.parse("2e^-").to_text).to eq("2e^-")
    end

    it "requires the charge superscript (bare e rejects)" do
      expect { AsciiChem.parse("e") }.to raise_error(AsciiChem::ParseError)
    end

    it "does not split a systematic element name such as Uue" do
      expect { AsciiChem.parse("Uue") }.to raise_error(AsciiChem::ParseError)
    end

    it "rejects a non-unit electron charge" do
      expect { AsciiChem.parse("e^2-") }.to raise_error(AsciiChem::ParseError)
    end

    it "renders HTML, LaTeX, MathML, and SVG deterministically" do
      formula = AsciiChem.parse("e^-")
      expect(formula.to_html).to eq('<span class="asciichem">e<sup>-</sup></span>')
      expect(formula.to_latex).to eq("\\ce{e^{-}}")
      expect(formula.to_mathml).to include("<msup>", "<mi mathvariant=\"normal\">e</mi>", "<mo>-</mo>")
      expect(formula.to_svg).to include("<svg")
    end

    it "round-trips through the wire form" do
      formula = AsciiChem.parse("2e^-")
      json = formula.to_model_json
      expect(json).to include('"type":"electron"', '"coefficient":"2"', '"charge":"-"')
      expect(AsciiChem::WireAdapter.from_model_json(json).to_text).to eq("2e^-")
    end

    it "round-trips through CML (the aci:electron extension)" do
      back = AsciiChem::Cml.parse(AsciiChem.parse("2e^-").to_cml)
      expect(back.nodes.first).to be_a(AsciiChem::Model::Electron)
      expect(back.to_text).to eq("2e^-")
    end
  end

  describe "half-reactions" do
    it "parses Fe^3+ + e^- -> Fe^2+ as a reaction with an electron term" do
      reaction = AsciiChem.parse("Fe^3+ + e^- -> Fe^2+").nodes.first
      expect(reaction).to be_a(AsciiChem::Model::Reaction)
      expect(reaction.reactants.map(&:class)).to eq(
        [AsciiChem::Model::Molecule, AsciiChem::Model::Electron]
      )
      expect(reaction.products.map(&:class)).to eq([AsciiChem::Model::Molecule])
      expect(AsciiChem.parse("Fe^3+ + e^- -> Fe^2+").to_text).to eq("Fe^3+ + e^- -> Fe^2+")
    end

    it "parses a coefficiented electron (Cu^2+ + 2e^- -> Cu(s))" do
      formula = AsciiChem.parse("Cu^2+ + 2e^- -> Cu(s)")
      reaction = formula.nodes.first
      expect(reaction.reactants.last).to be_a(AsciiChem::Model::Electron)
      expect(reaction.reactants.last.coefficient).to eq("2")
      expect(formula.to_text).to eq("Cu^2+ + 2e^- -> Cu(s)")
    end

    it "lints balanced half-reactions clean" do
      expect(AsciiChem::Linter.run(AsciiChem.parse("Fe^3+ + e^- -> Fe^2+"))).to be_empty
      expect(AsciiChem::Linter.run(AsciiChem.parse("Cu^2+ + 2e^- -> Cu(s)"))).to be_empty
    end

    it "flags an unbalanced half-reaction charge" do
      messages = AsciiChem::Linter.run(AsciiChem.parse("Cu^2+ + e^- -> Cu(s)")).map(&:message)
      expect(messages).to include(a_string_matching(/charge is not balanced/))
    end

    it "counts electrons in charge conservation, not element conservation" do
      messages = AsciiChem::Linter.run(AsciiChem.parse("Fe^3+ + e^- -> Fe^2+")).map(&:message)
      expect(messages).to be_empty
    end

    it "round-trips the electron term through the wire form" do
      formula = AsciiChem.parse("Fe^3+ + e^- -> Fe^2+")
      json = formula.to_model_json
      expect(json).to include('"type":"electron"')
      expect(AsciiChem::WireAdapter.from_model_json(json).to_text)
        .to eq("Fe^3+ + e^- -> Fe^2+")
    end

    it "round-trips through CML" do
      formula = AsciiChem.parse("Fe^3+ + e^- -> Fe^2+")
      back = AsciiChem::Cml.parse(formula.to_cml)
      expect(back.to_text).to eq("Fe^3+ + e^- -> Fe^2+")
    end
  end

  describe "electrochemical cell notation" do
    let(:cell_text) { "Zn(s) | Zn^2+(aq) || Cu^2+(aq) | Cu(s)" }

    it "parses the two half-cells around the salt bridge" do
      cell = AsciiChem.parse(cell_text).nodes.first
      expect(cell).to be_a(AsciiChem::Model::Cell)
      expect(cell.left).to be_a(AsciiChem::Model::HalfCell)
      expect(cell.left.species.map(&:to_text)).to eq(["Zn(s)", "Zn^2+(aq)"])
      expect(cell.right.species.map(&:to_text)).to eq(["Cu^2+(aq)", "Cu(s)"])
      expect(AsciiChem.parse(cell_text).to_text).to eq(cell_text)
    end

    it "canonicalises whitespace around the separators" do
      compact = "Zn(s)|Zn^2+(aq)||Cu^2+(aq)|Cu(s)"
      expect(AsciiChem.parse(compact).to_text).to eq(cell_text)
    end

    it "accepts a half-cell with more than two species" do
      source = "A | B | C || D | E"
      cell = AsciiChem.parse(source).nodes.first
      expect(cell.left.species.length).to eq(3)
      expect(cell.right.species.length).to eq(2)
      expect(AsciiChem.parse(source).to_text).to eq(source)
    end

    it "requires the salt bridge" do
      expect { AsciiChem.parse("Zn(s) | Zn^2+(aq)") }.to raise_error(AsciiChem::ParseError)
    end

    it "rejects a bare salt bridge and a dangling one" do
      expect { AsciiChem.parse("||") }.to raise_error(AsciiChem::ParseError)
      expect { AsciiChem.parse("Zn(s) || Cu(s) ||") }.to raise_error(AsciiChem::ParseError)
    end

    it "renders HTML, LaTeX, MathML, and SVG" do
      formula = AsciiChem.parse(cell_text)
      expect(formula.to_html).to include("Zn(s) | Zn<sup>2+</sup>(aq) || Cu<sup>2+</sup>(aq) | Cu(s)")
      expect(formula.to_latex).to include("|", "||")
      expect(formula.to_mathml).to include("<mo>|</mo>", "<mo>||</mo>")
      expect(formula.to_svg).to include("<svg")
    end

    it "round-trips through the wire form" do
      formula = AsciiChem.parse(cell_text)
      json = formula.to_model_json
      expect(json).to include('"type":"cell"')
      expect(AsciiChem::WireAdapter.from_model_json(json).to_text).to eq(cell_text)
    end

    it "round-trips through CML (the aci:cell extension)" do
      formula = AsciiChem.parse(cell_text)
      back = AsciiChem::Cml.parse(formula.to_cml)
      expect(back.nodes.first).to be_a(AsciiChem::Model::Cell)
      expect(back.to_text).to eq(cell_text)
    end
  end
end

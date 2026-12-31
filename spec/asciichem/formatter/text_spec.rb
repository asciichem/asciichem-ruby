# frozen_string_literal: true

require "spec_helper"

# Round-trip conformance: AsciiChem.parse(s).to_text == s for any
# canonical input. The Text formatter is the canonicaliser — equivalent
# inputs map to the same output, and canonical inputs round-trip
# exactly.
RSpec.describe AsciiChem::Formatter::Text do
  cases = [
    # atoms
    "H",
    "He",
    "C",
    # subscripts
    "H_2",
    "H_2O",
    "Ca(OH)_2",
    "H_2SO_4",
    # isotopes — the headline semantic fix
    "^14C",
    "^131I",
    # charges
    "Ca^2+",
    "Cl^-",
    "SO_4^2-",
    # stoichiometric coefficients
    "2H_2O",
    "3H_2",
    # bonds — linear structural notation
    "H-O-H",
    "H_2C=CH_2",
    "HC#CH",
    # reactions
    "2H_2 + O_2 -> 2H_2O",
    "N_2 + 3H_2 <=>[Fe][400°C] 2NH_3",
    "A + B <-> C"
  ]

  cases.each do |input|
    it "round-trips #{input.inspect}" do
      rendered = AsciiChem.parse(input).to_text
      expect(rendered).to eq(input)
    end
  end

  describe "canonicalisation" do
    it "normalises +2 charge to 2+ (IUPAC number-then-sign)" do
      atom = AsciiChem.parse("Ca^+2").nodes.first.nodes.first
      expect(atom.charge).to eq("2+")
    end

    it "accepts implicit subscript on hydrogen (H2 -> H_2)" do
      # Hydrogen is the special case: H cannot form ring closures
      # (only 1 bond), so bare digits after H are unambiguously
      # subscripts. Lets users write H2O, CH4, NH3 without `_`.
      # Ring closures on other elements (`C1-C-C1` is cyclohexane)
      # remain unchanged.
      expect(AsciiChem.parse("H2").to_text).to eq("H_2")
      expect(AsciiChem.parse("H2O").to_text).to eq("H_2O")
      expect(AsciiChem.parse("CH4").to_text).to eq("CH_4")
      expect(AsciiChem.parse("NH3").to_text).to eq("NH_3")
    end
  end

  describe "beyond-formulas constructs" do
    it "round-trips a crystal with cell parameters" do
      source = "crystal[NaCl](a=5.64,b=5.64,c=5.64,sg=Fm-3m){Na@f(0,0,0)}"
      expect(AsciiChem.parse(source).to_text).to eq(source)
    end

    it "keeps the parameter parens only when a parameter is present" do
      source = "crystal[x](a=1){Na@f(0,0,0)}"
      expect(AsciiChem.parse(source).to_text).to eq(source)
      expect(AsciiChem.parse("crystal[x]{Na@f(0,0,0)}").to_text).to eq("crystal[x]{Na@f(0,0,0)}")
    end

    it "round-trips a calculation property with units" do
      expect(AsciiChem.parse("calc(b3lyp){energy: -234.5 Hartree}").to_text)
        .to eq("calc(b3lyp){\n  energy: -234.5 Hartree\n}")
    end

    it "round-trips a spectrum with type, params and peaks" do
      expect(AsciiChem.parse(%(spectrum[nmr](type=1H){1.2: 3H s "CH3"})).to_text)
        .to eq(%(spectrum[nmr](type=1H){\n  1.2: 3H s "CH3"\n}))
    end

    it "renders zmatrix rows with padded columns" do
      source = "zmatrix{\n  C1\n  H2 C1 1.09\n  H3 C1 1.09 H2 109.5\n}"
      expected = "zmatrix{\n  C1\n  H2  C1  1.09\n  H3  C1  1.09  H2  109.5\n}"
      expect(AsciiChem.parse(source).to_text).to eq(expected)
    end

    it "round-trips a mechanism with steps, flows and spectators" do
      source = "mechanism{\n  step1: A -> B\n  step2: B -> C | flow: C > D\n}"
      expect(AsciiChem.parse(source).to_text).to eq(source)
    end

    it "round-trips a reaction cascade" do
      expect(AsciiChem.parse("A -> B -> C").to_text).to eq("A -> B -> C")
    end

    it "round-trips atom coordinates and annotations" do
      ["C@(10,20)", "C@(10,20,30)", "Na@f(0.1,0.2,0.3)",
       "H_2O @name(\"water\") @cas(\"7732-18-5\")"].each do |source|
        expect(AsciiChem.parse(source).to_text).to eq(source)
      end
    end

    it "round-trips an electron configuration with a term symbol" do
      expect(AsciiChem.parse("1s^2 2s^2 ^3P_2").to_text).to eq("1s^2 2s^2 ^3P_2")
    end

    it "round-trips ring closures" do
      expect(AsciiChem.parse("C1-C-C-C-C-C1").to_text).to eq("C1-C-C-C-C-C1")
    end
  end
end

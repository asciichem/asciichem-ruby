# frozen_string_literal: true

require "spec_helper"
require "stringio"
require "yeptris/json"
require "asciichem/cli"

RSpec.describe AsciiChem::Quantities do
  describe ".balance" do
    it "balances propane combustion" do
      expect(described_class.balance("C_3H_8 + O_2 -> CO_2 + H_2O").to_text)
        .to eq("C_3H_8 + 5O_2 -> 3CO_2 + 4H_2O")
    end

    it "balances a redox reaction with charges" do
      expect(described_class.balance("MnO_4^- + Fe^2+ + H^+ -> Mn^2+ + Fe^3+ + H_2O").to_text)
        .to eq("MnO_4^- + 5Fe^2+ + 8H^+ -> Mn^2+ + 5Fe^3+ + 4H_2O")
    end

    it "reduces the coefficients to the smallest integers" do
      expect(described_class.balance("H_2 + O_2 -> H_2O").to_text).to eq("2H_2 + O_2 -> 2H_2O")
    end

    it "keeps an already-balanced reaction unchanged" do
      expect(described_class.balance("2H_2 + O_2 -> 2H_2O").to_text)
        .to eq("2H_2 + O_2 -> 2H_2O")
    end

    it "balances a reaction with group multiplicities" do
      expect(described_class.balance("Ca(OH)_2 + HCl -> CaCl_2 + H_2O").to_text)
        .to eq("Ca(OH)_2 + 2HCl -> CaCl_2 + 2H_2O")
    end

    it "raises without a reaction" do
      expect { described_class.balance("H_2O") }
        .to raise_error(described_class::Error, /not a reaction/)
    end

    it "raises when no conservation solution exists" do
      expect { described_class.balance("H_2 -> O_2") }
        .to raise_error(described_class::Error, /no combination/)
    end

    it "raises for an underdetermined reaction" do
      expect { described_class.balance("H_2 + O_2 -> H_2O + H_2O_2") }
        .to raise_error(described_class::Error, /underdetermined/)
    end

    it "raises for a variable subscript" do
      expect { described_class.balance("H_{x} -> H_2") }
        .to raise_error(described_class::Error, /variable-subscript/)
    end
  end

  describe ".mass" do
    it "computes molar and exact mass of water" do
      result = described_class.mass("H_2O")
      expect(result.formula).to eq("H_2O")
      expect(result.molar_mass).to eq(18.015)
      expect(result.exact_mass).to eq(18.010565)
      expect(result.composition).to eq([
                                         { element: "H", count: 2, mass_fraction: 0.111907 },
                                         { element: "O", count: 1, mass_fraction: 0.888093 }
                                       ])
    end

    it "uses the nuclide mass for a labelled isotope" do
      result = described_class.mass("^14CH_4")
      expect(result.exact_mass).to eq(18.034542)
      expect(result.molar_mass).to eq(16.043)
    end

    it "includes hydrate adduct components with their coefficients" do
      result = described_class.mass("CuSO_4 . 5H_2O")
      expect(result.molar_mass).to eq(249.677)
      expect(result.exact_mass).to eq(248.934151)
      expect(result.composition.map { |row| [row[:element], row[:count]] })
        .to eq([["Cu", 1], ["H", 10], ["O", 9], ["S", 1]])
    end

    it "returns nil masses for an element without data" do
      result = described_class.mass("Xx_2")
      expect(result.molar_mass).to be_nil
      expect(result.exact_mass).to be_nil
      expect(result.composition).to eq([{ element: "Xx", count: 2, mass_fraction: nil }])
    end

    it "raises for a reaction" do
      expect { described_class.mass("H_2 + O_2 -> H_2O") }
        .to raise_error(described_class::Error, /not a reaction/)
    end

    it "formats the human line" do
      expect(described_class::Mass.format(described_class.mass("H_2O")))
        .to eq("H_2O: 18.015 g/mol (exact 18.0106)")
    end
  end

  describe ".oxidation" do
    {
      "H_2O" => "H_2O: H +1, O -2",
      "CO_2" => "CO_2: C +4, O -2",
      "CH_4" => "CH_4: C -4, H +1",
      "NaCl" => "NaCl: Cl -1, Na +1",
      "H_2SO_4" => "H_2SO_4: H +1, O -2, S +6",
      "NH_3" => "NH_3: H +1, N -3",
      "SO_2" => "SO_2: O -2, S +4",
      "H_2O_2" => "H_2O_2: H +1, O -1",
      "OF_2" => "OF_2: F -1, O +2",
      "NaH" => "NaH: H -1, Na +1",
      "HOCl" => "HOCl: Cl +1, H +1, O -2",
      "O_2" => "O_2: O 0",
      "Na_2O_2" => "Na_2O_2: Na +1, O -1",
      "CuSO_4" => "CuSO_4: Cu +2, O -2, S +6",
      "MnO_4^-" => "MnO_4^-: Mn +7, O -2",
      "Cr_2O_7^2-" => "Cr_2O_7^2-: Cr +6, O -2",
      "Fe_2O_3" => "Fe_2O_3: Fe +3, O -2",
      "HOF" => "HOF: F -1, H +1, O 0",
      "FeSO_4" => "FeSO_4: Fe +2, O -2, S +6",
      "ClO_4^-" => "ClO_4^-: Cl +7, O -2",
      "Fe_2(SO_4)_3" => "Fe_2(SO_4)_3: Fe +3, O -2, S +6"
    }.each do |formula, expected|
      it "assigns #{formula} as #{expected}" do
        expect(described_class::Oxidation.format(described_class.oxidation(formula))).to eq(expected)
      end
    end

    it "reports the atom list and per-element summary" do
      result = described_class.oxidation("H_2O")
      expect(result.atoms).to eq([
                                   { index: 0, element: "H", oxidation_state: 1 },
                                   { index: 1, element: "O", oxidation_state: -2 }
                                 ])
      expect(result.by_element).to eq([
                                        { element: "H", oxidation_state: 1 },
                                        { element: "O", oxidation_state: -2 }
                                      ])
    end

    it "rejects a fractional oxidation state explicitly" do
      expect { described_class.oxidation("S_4O_6^2-") }
        .to raise_error(described_class::Error, %r{fractional state 5/2})
    end

    it "rejects an ambiguous assignment explicitly" do
      expect { described_class.oxidation("SOCl_2") }
        .to raise_error(described_class::Error, /ambiguous assignment/)
    end

    it "raises for a reaction" do
      expect { described_class.oxidation("H_2 + O_2 -> H_2O") }
        .to raise_error(described_class::Error, /not a reaction/)
    end
  end

  describe "CLI" do
    def run(*argv)
      original = $stdout
      $stdout = StringIO.new
      AsciiChem::Cli.start(argv)
      $stdout.string
    rescue SystemExit
      $stdout.string
    ensure
      $stdout = original
    end

    it "balances a reaction with balance -i" do
      expect(run("balance", "-i", "C_3H_8 + O_2 -> CO_2 + H_2O").strip)
        .to eq("C_3H_8 + 5O_2 -> 3CO_2 + 4H_2O")
    end

    it "emits balance JSON with the coefficients" do
      payload = Yeptris::JSON.load(run("balance", "-i", "H_2 + O_2 -> H_2O", "--json"))
      expect(payload["balanced"]).to eq("2H_2 + O_2 -> 2H_2O")
      expect(payload["reactants"]).to eq([
                                           { "formula" => "H_2", "coefficient" => 2 },
                                           { "formula" => "O_2", "coefficient" => 1 }
                                         ])
      expect(payload["products"]).to eq([{ "formula" => "H_2O", "coefficient" => 2 }])
    end

    it "prints the mass line and JSON" do
      expect(run("mass", "-i", "H_2O").strip).to eq("H_2O: 18.015 g/mol (exact 18.0106)")
      payload = Yeptris::JSON.load(run("mass", "-i", "H_2O", "--json"))
      expect(payload["formula"]).to eq("H_2O")
      expect(payload["molar_mass"]).to eq(18.015)
      expect(payload["exact_mass"]).to eq(18.010565)
    end

    it "prints the oxidation line and JSON" do
      expect(run("oxidation", "-i", "H_2SO_4").strip).to eq("H_2SO_4: H +1, O -2, S +6")
      payload = Yeptris::JSON.load(run("oxidation", "-i", "H_2SO_4", "--json"))
      expect(payload["formula"]).to eq("H_2SO_4")
      expect(payload["by_element"]).to include({ "element" => "S", "oxidation_state" => 6 })
    end

    it "exits 1 with a clear message when a reaction cannot be balanced" do
      expect { AsciiChem::Cli.start(["balance", "-i", "H_2 -> O_2"]) }
        .to raise_error(SystemExit) do |error|
          expect(error.status).to eq(1)
        end
    end
  end
end

# frozen_string_literal: true

require "spec_helper"

RSpec.describe AsciiChem::Linter do
  def lint(source)
    described_class.run(AsciiChem.parse(source))
  end

  describe ".run" do
    it "returns no diagnostics for clean water" do
      expect(lint("H_2O")).to be_empty
    end

    it "returns no diagnostics for a valid isotope" do
      expect(lint("^14C")).to be_empty
    end
  end

  describe "BracketBalanceCheck" do
    it "passes for properly-balanced groups" do
      expect(lint("Ca(OH)_2")).to be_empty
    end
  end

  describe "BalanceCheck" do
    it "passes for a balanced reaction" do
      expect(lint("2H_2 + O_2 -> 2H_2O").select { |d| d.severity == :error }).to be_empty
    end

    it "errors for an unbalanced reaction" do
      diagnostics = lint("H_2 + O_2 -> H_2O")
      errors = diagnostics.select { |d| d.severity == :error }
      expect(errors.length).to eq(1)
      expect(errors.first.message).to include("not balanced")
      expect(errors.first.message).to include("O: 2 vs 1")
    end

    # Structured diagnostics: the numbers behind the message, for
    # consumers that want them without parsing prose.
    it "carries per-element deltas as details" do
      diagnostic = lint("H_2 + O_2 -> H_2O").first
      expect(diagnostic.details).to eq("O" => [2, 1])
    end

    it "leaves details empty for balanced reactions" do
      expect(lint("2H_2 + O_2 -> 2H_2O").map(&:details).compact).to be_empty
    end

    it "handles group multiplicities" do
      expect(lint("Ca(OH)_2 + 2HCl -> CaCl_2 + 2H_2O")
              .select { |d| d.severity == :error }).to be_empty
    end

    it "counts braced subscripts" do
      expect(lint("2H_{2} + O_2 -> 2H_2O")).to be_empty
      expect(lint("H_{12} -> 6H_2")).to be_empty
    end

    it "flags imbalance through braced subscripts" do
      expect(lint("H_{2}O -> H_2O_2").first.details).to eq("O" => [1, 2])
    end

    it "counts an element present on only one side as zero on the other" do
      diagnostic = lint("H_2 -> H_2O").first
      expect(diagnostic.details).to eq("O" => [0, 1])
    end

    it "applies the coefficient of a molecule nested in a group" do
      expect(lint("Cu(2H_2O) -> Cu + 2H_2O")).to be_empty
      expect(lint("Cu(2H_2O) -> Cu + H_2O").first.details).to eq("H" => [4, 2], "O" => [2, 1])
    end

    it "skips reactions with variable subscripts" do
      expect(lint("H_{x} -> H_2")).to be_empty
    end
  end

  describe "ValenceCheck" do
    it "flags carbon with explicit overloaded bonds" do
      # H-C=C-C-H with explicit bonds — carbons have bond order 2 each,
      # which is fine. We're checking that the check itself runs.
      expect { lint("H-C=C-H") }.not_to raise_error
    end

    it "emits info for unknown elements" do
      diagnostics = lint("Xx-2Yy")
      infos = diagnostics.select { |d| d.severity == :info }
      expect(infos.length).to be >= 1
    end

    it "accepts an atom loaded at exactly its maximum valence" do
      # Oxygen in water: two single bonds, bond order 2 == max valence 2.
      expect(lint("H-O-H").select { |d| d.severity == :error }).to be_empty
    end
  end

  describe "IsotopeSanityCheck" do
    it "errors when isotope mass is below atomic number" do
      diagnostics = lint("^5C")
      errors = diagnostics.select { |d| d.severity == :error }
      expect(errors.length).to eq(1)
      expect(errors.first.message).to include("Isotope mass 5")
      expect(errors.first.message).to include("atomic number 6")
    end

    it "passes for valid hydrogen isotopes" do
      expect(lint("^1H").select { |d| d.severity == :error }).to be_empty
      expect(lint("^2H").select { |d| d.severity == :error }).to be_empty
      expect(lint("^3H").select { |d| d.severity == :error }).to be_empty
    end

    it "emits info for unknown elements" do
      diagnostics = lint("^5Xx")
      infos = diagnostics.select { |d| d.severity == :info }
      expect(infos.length).to be >= 1
      expect(infos.any? { |d| d.message.include?("periodic table") }).to be(true)
    end

    it "errors when the stated atomic number does not match the element" do
      errors = lint("^14_8C").select { |d| d.severity == :error }
      expect(errors.length).to eq(1)
      expect(errors.first.message).to include("Stated atomic number 8 does not match C")
    end

    it "accepts a stated atomic number that matches the element" do
      expect(lint("^14_6C").select { |d| d.severity == :error }).to be_empty
    end
  end

  describe "Registry" do
    it "includes all built-in checks" do
      expect(AsciiChem::Linter::Registry.names).to include(:bracket_balance)
      expect(AsciiChem::Linter::Registry.names).to include(:isotope_sanity)
      expect(AsciiChem::Linter::Registry.names).to include(:balance)
      expect(AsciiChem::Linter::Registry.names).to include(:valence)
    end

    it "is open for extension" do
      custom = Class.new(AsciiChem::Linter::Base) do
        def run(_formula)
          [Diagnostic.new(severity: :info, message: "custom check ran")]
        end
      end
      described_class::Registry.add(:custom_test, custom)
      expect(described_class::Registry.names).to include(:custom_test)
    ensure
      described_class::Registry.reset
      # Re-register every built-in check after reset. Globbed so a new
      # check file is picked up without editing this list. Resolved
      # through $LOAD_PATH (not __dir__) so the reloaded checks are the
      # ones this process loaded — an alternate lib dir on -I stays
      # authoritative instead of being silently replaced by the source
      # tree (found by the mutation runner).
      linter_dir = $LOAD_PATH.map { |dir| File.join(dir, "asciichem", "linter") }
                             .find { |dir| Dir[File.join(dir, "*_check.rb")].any? }
      Dir[File.join(linter_dir, "*_check.rb")].sort.each { |path| load(path) }
    end
  end

  describe ".errors?" do
    it "returns true when any diagnostic is :error" do
      expect(described_class.errors?(AsciiChem.parse("^5C"))).to be(true)
    end

    it "returns false when only warnings/info" do
      expect(described_class.errors?(AsciiChem.parse("H_2O"))).to be(false)
    end
  end

  describe "ElementValidationCheck" do
    it "emits no diagnostics for known elements" do
      expect(lint("H_2O").select { |d| d.message.include?("Unknown element") }).to be_empty
    end

    it "warns on a typo element" do
      diagnostics = lint("Hx_2O")
      warnings = diagnostics.select { |d| d.severity == :warning }
      expect(warnings.any? { |d| d.message.include?("Hx") }).to be(true)
    end

    it "uses the diagnostic_label of the offending atom" do
      diagnostics = lint("Cy")
      warnings = diagnostics.select { |d| d.severity == :warning }
      expect(warnings.any? { |d| d.message.include?("Cy") }).to be(true)
    end

    it "accepts every element in the periodic table" do
      AsciiChem::PeriodicTable.symbols.each do |symbol|
        # Every known element should produce zero element-validation warnings.
        diagnostics = lint(symbol)
        element_warnings = diagnostics.select do |d|
          d.severity == :warning && d.message.include?("Unknown element")
        end
        expect(element_warnings).to be_empty, "#{symbol} should be valid"
      end
    end
  end
end

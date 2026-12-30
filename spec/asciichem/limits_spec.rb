# frozen_string_literal: true

require "spec_helper"

# Resource limits for untrusted input (asciichem-rs#144): input size and
# bracket nesting depth, enforced before the parser runs.
RSpec.describe AsciiChem::Limits do
  describe "constants" do
    it "caps input size at 1 MiB and nesting depth at 32" do
      expect(described_class::MAX_INPUT_BYTES).to eq(1_048_576)
      expect(described_class::MAX_NESTING_DEPTH).to eq(32)
    end
  end

  describe ".nesting_depth" do
    it "counts nested brackets, parens and braces" do
      expect(described_class.nesting_depth("Ca(OH)_2")).to eq(1)
      expect(described_class.nesting_depth("(NH_4)_2SO_4")).to eq(1)
      expect(described_class.nesting_depth("crystal(a=1){C@f(0,0,0)}")).to eq(2)
      expect(described_class.nesting_depth("H_2O")).to eq(0)
    end

    it "ignores quoted text and backtick math" do
      expect(described_class.nesting_depth('"(((("')).to eq(0)
      expect(described_class.nesting_depth("`((((`")).to eq(0)
    end
  end

  describe ".check!" do
    it "accepts input at the limits" do
      expect(described_class.check!("a" * described_class::MAX_INPUT_BYTES)).to be_a(String)
      depth = described_class::MAX_NESTING_DEPTH
      expect(described_class.check!("#{'(' * depth}x#{')' * depth}")).to be_a(String)
    end

    it "rejects input one byte over the size limit" do
      source = "a" * (described_class::MAX_INPUT_BYTES + 1)
      expect { described_class.check!(source) }
        .to raise_error(AsciiChem::LimitError, /input limit exceeded: .* bytes/)
    end

    it "rejects input one level over the depth limit" do
      depth = described_class::MAX_NESTING_DEPTH + 1
      expect { described_class.check!("#{'(' * depth}x#{')' * depth}") }
        .to raise_error(AsciiChem::LimitError, /input limit exceeded: nesting depth #{depth}/)
    end

    it "skips the depth check when nesting: false" do
      depth = described_class::MAX_NESTING_DEPTH + 1
      expect(described_class.check!("#{'(' * depth}x", nesting: false)).to be_a(String)
    end
  end

  describe "parse entry points" do
    it "raises LimitError from AsciiChem.parse on a too-deep source" do
      depth = described_class::MAX_NESTING_DEPTH + 1
      source = "#{'(' * depth}x#{')' * depth}"
      expect { AsciiChem.parse(source) }.to raise_error(AsciiChem::LimitError)
    end

    it "raises LimitError from AsciiChem.parse on an oversized source" do
      source = "H_2O #{' ' * described_class::MAX_INPUT_BYTES}"
      expect { AsciiChem.parse(source) }
        .to raise_error(AsciiChem::LimitError, /input limit exceeded/)
    end

    it "raises LimitError from parse_smiles and parse_molfile on oversized input" do
      source = "C" * (described_class::MAX_INPUT_BYTES + 1)
      expect { AsciiChem.parse_smiles(source) }.to raise_error(AsciiChem::LimitError)
      expect { AsciiChem.parse_molfile(source) }.to raise_error(AsciiChem::LimitError)
    end

    it "keeps LimitError a ParseError" do
      expect(AsciiChem::LimitError.ancestors).to include(AsciiChem::ParseError)
    end
  end
end

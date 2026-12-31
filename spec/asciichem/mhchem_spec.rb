# frozen_string_literal: true

require "spec_helper"
require "stringio"
require "asciichem/cli"

RSpec.describe AsciiChem::Mhchem do
  def parsed_text(source)
    described_class.parse(source).to_text
  end

  describe ".parse formulas" do
    {
      '\ce{H2O}' => "H_2O",
      '\ce{Ca^{2+}}' => "Ca^2+",
      '\ce{SO4^2-}' => "SO_4^2-",
      '\ce{^{14}C}' => "^14C",
      '\ce{^14C}' => "^14C",
      '\ce{^{14}_{6}C}' => "^14_6C",
      '\ce{2 H2O}' => "2H_2O",
      '\ce{H2O(l)}' => "H_2O(l)",
      '\ce{NaCl(aq)}' => "NaCl(aq)",
      '\ce{AgCl(s)}' => "AgCl(s)",
      '\ce{CO2(g)}' => "CO_2(g)",
      '\ce{H2O (l)}' => "H_2O(l)",
      '\ce{H2O\text{(l)}}' => "H_2O(l)",
      '\ce{Ca(OH)2}' => "Ca(OH)_2",
      '\ce{(NH4)2SO4}' => "(NH_4)_2SO_4",
      '\ce{Na+}' => "Na^+",
      '\ce{Cl-}' => "Cl^-",
      '\ce{Fe3+}' => "Fe^3+",
      '\ce{Na+(aq)}' => "Na^+(aq)",
      '\ce{SO4^2-(aq)}' => "SO_4^2-(aq)",
      '\ce{CuSO4.5H2O}' => "CuSO_4 . 5H_2O",
      '\ce{CuSO4 . 5H2O}' => "CuSO_4 . 5H_2O",
      '\ce{CuSO4\cdot 5H2O}' => "CuSO_4 . 5H_2O",
      '\ce{A-B}' => "A-B",
      '\ce{A=B}' => "A=B",
      '\ce{A#B}' => "A#B",
      '\ce{A\bond{-}B}' => "A-B",
      '\ce{A\bond{=}B}' => "A=B",
      '\ce{A\bond{#}B}' => "A#B",
      '\ce{A\bond{->}B}' => "A~>B",
      '\ce{A\bond{>}B}' => "A>-B",
      '\ce{A\bond{<}B}' => "A-<B",
      '\ce{A\bond{~}B}' => "A~~B",
      '\ce{[Fe(CN)6]}' => "[Fe(CN)_6]"
    }.each do |source, expected|
      it "imports #{source} as #{expected}" do
        expect(parsed_text(source)).to eq(expected)
      end
    end
  end

  describe ".parse reactions" do
    {
      '\ce{2H2 + O2 -> 2H2O}' => "2H_2 + O_2 -> 2H_2O",
      '\ce{A <- B}' => "A <- B",
      '\ce{A <=> B}' => "A <=> B",
      '\ce{A <-> B}' => "A <-> B",
      '\ce{A <=>> B}' => "A <=> B",
      '\ce{A <<=> B}' => "A <=> B",
      '\ce{A ->[heat] B}' => "A ->[heat] B",
      '\ce{A ->[][water] B}' => "A ->[][water] B",
      '\ce{A ->[cat: Pd][water] B}' => "A ->[cat: Pd][water] B",
      '\ce{A ->[][] B}' => "A -> B",
      '\ce{A -> B -> C}' => "A -> B -> C",
      '\ce{MnO4^- + Fe^2+ + H^+ -> Mn^2+ + Fe^3+ + H2O}' =>
        "MnO_4^- + Fe^2+ + H^+ -> Mn^2+ + Fe^3+ + H_2O",
      '\ce{Fe^{3+} + 3OH^- -> Fe(OH)3(s)}' =>
        "Fe^3+ + 3OH^- -> Fe(OH)_3(s)"
    }.each do |source, expected|
      it "imports #{source} as #{expected}" do
        expect(parsed_text(source)).to eq(expected)
      end
    end
  end

  describe ".parse \\pu and math" do
    it "imports \\pu{...} as an embedded-math node with the content verbatim" do
      formula = described_class.parse('\pu{123 kJ mol-1}')
      expect(formula.nodes.first).to be_a(AsciiChem::Model::EmbeddedMath)
      expect(formula.nodes.first.source).to eq("123 kJ mol-1")
      expect(formula.to_text).to eq("`123 kJ mol-1`")
    end

    it "imports $...$ math inside \\ce{} the same way" do
      expect(described_class.parse('\ce{$123 kJ mol-1$}').to_text)
        .to eq("`123 kJ mol-1`")
    end

    it "imports a sequence of macros into one formula" do
      expect(described_class.parse('\ce{H2O} \pu{18 g mol-1}').to_text)
        .to eq("H_2O `18 g mol-1`")
    end
  end

  describe "LaTeX round trip" do
    round_trip_sources = [
      '\ce{H2O}',
      '\ce{Ca^{2+}}',
      '\ce{SO4^2-}',
      '\ce{^{14}C}',
      '\ce{2 H2O}',
      '\ce{H2O(l)}',
      '\ce{Ca(OH)2}',
      '\ce{CuSO4.5H2O}',
      '\ce{A-B}',
      '\ce{A~>B}',
      '\ce{A>-B}',
      '\ce{A-<B}',
      '\ce{A~~B}',
      '\ce{A\equiv{}B}',
      '\ce{2H2 + O2 -> 2H2O}',
      '\ce{A ->[cat: Pd][water] B}',
      '\ce{Fe^{3+} + 3OH^- -> Fe(OH)3(s)}'
    ]
    round_trip_sources.each do |source|
      it "round-trips #{source} through to_latex and re-import" do
        model = described_class.parse(source)
        latex = model.to_latex
        expect(latex).to start_with('\ce{')
        reimported = described_class.parse(latex)
        expect(reimported.to_text).to eq(model.to_text)
      end
    end
  end

  describe "rejections" do
    {
      '' => [/mhchem: input is empty at character 1/],
      'H2O' => [/expected \\ce\{\.\.\.\} or \\pu\{\.\.\.\} at character 1/],
      '\bond{-}' => [/expected \\ce\{\.\.\.\} or \\pu\{\.\.\.\} at character 1/],
      '\ce{H2O' => [/unterminated macro group at character 1/],
      '\ce{}' => [/expected a chemical formula at character 5/],
      '\ce{\frac{A}{B}}' => [/unsupported command \\frac at character 5/],
      '\ce{H2O2%}' => [/unsupported construct "%" at character 9/],
      '\ce{[Fe(CN)6]^4-}' => [/charge on a group is unsupported at character 14/],
      '\ce{A ->}' => [/missing product after arrow at character 9/],
      '\ce{A ->[unterminated B}' => [/unterminated arrow conditions at character 9/],
      '\ce{A ->[\frac{x}{y}] B}' => [/command in arrow conditions is unsupported at character 10/],
      '\ce{\bond{xyz}}' => [/unsupported \\bond\{xyz\} at character 5/],
      '\ce{H_{x}}' => [/unsupported subscript "x" at character 6/],
      '\ce{A^2}' => [/unsupported superscript "2" at character 6/],
      '\ce{^14}' => [/isotope prefix without a following element at character 5/],
      '\ce{H2O} extra' => [/expected \\ce\{\.\.\.\} or \\pu\{\.\.\.\} at character 10/],
      '\pu{}' => [/empty \\pu\{\} at character 1/]
    }.each do |source, patterns|
      it "rejects #{source.inspect} with a positioned error" do
        expect { described_class.parse(source) }
          .to raise_error(AsciiChem::ParseError, *patterns)
      end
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

    it "converts mhchem input to AsciiChem text with --from mhchem" do
      out = run("convert", "-i", '\ce{2H2 + O2 -> 2H2O}', "--from", "mhchem", "-t", "text")
      expect(out.strip).to eq("2H_2 + O_2 -> 2H_2O")
    end

    it "renders mhchem to LaTeX with -t latex" do
      out = run("convert", "-i", '\ce{Ca^{2+}}', "--from", "mhchem", "-t", "latex")
      expect(out.strip).to eq('\ce{Ca^{2+}}')
    end

    it "exits 1 with a positioned mhchem error" do
      expect { AsciiChem::Cli.start(["convert", "-i", '\ce{\frac{A}{B}}', "--from", "mhchem"]) }
        .to raise_error(SystemExit) { |error| expect(error.status).to eq(1) }
    end
  end
end

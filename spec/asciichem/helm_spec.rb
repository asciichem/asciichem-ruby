# frozen_string_literal: true

require "spec_helper"
require "stringio"
require "asciichem/cli"

RSpec.describe AsciiChem::Helm do
  describe "peptide ingest" do
    it "parses three-letter HELM peptide monomers into a Peptide node" do
      formula = described_class.parse("PEPTIDE1{His.Ser.Gln}$$$$V2.0")
      node = formula.nodes.first
      expect(node).to be_a(AsciiChem::Model::Peptide)
      expect(node.name).to be_nil
      expect(node.direction).to eq("N->C")
      expect(node.n_cap).to be_nil
      expect(node.c_cap).to be_nil
      expect(node.residues.map(&:code)).to eq(%w[His Ser Gln])
      expect(node.residues.map(&:modification)).to eq([nil, nil, nil])
      expect(formula.to_text).to eq("peptide(direction=N->C){His-Ser-Gln}")
    end

    it "maps the 20 standard one-letter codes to three-letter codes" do
      source = "PEPTIDE1{A.R.N.D.C.Q.E.G.H.I.L.K.M.F.P.S.T.W.Y.V}$$$$V2.0"
      expected = %w[Ala Arg Asn Asp Cys Gln Glu Gly His Ile Leu Lys Met Phe Pro Ser Thr Trp Tyr Val]
      node = described_class.parse(source).nodes.first
      expect(node.residues.map(&:code)).to eq(expected)
    end

    it "maps the one-letter codes U and O to Sec and Pyl" do
      node = described_class.parse("PEPTIDE1{U.O}$$$$V2.0").nodes.first
      expect(node.residues.map(&:code)).to eq(%w[Sec Pyl])
    end

    it "maps [dX] D-residues to the D modification" do
      node = described_class.parse("PEPTIDE1{[dA].G.[dS]}$$$$V2.0").nodes.first
      expect(node.residues.map(&:code)).to eq(%w[Ala Gly Ser])
      expect(node.residues.map(&:modification)).to eq(["D", nil, "D"])
    end

    it "parses bracketed prefix and suffix residue modifications" do
      node = described_class.parse("PEPTIDE1{[Ac-Ala].G.[Ser-NH2]}$$$$V2.0").nodes.first
      expect(node.residues.map(&:code)).to eq(%w[Ala Gly Ser])
      expect(node.residues.map(&:modification)).to eq(["Ac", nil, "NH2"])
    end

    it "parses generic terminal caps and the [ac]/[am] aliases" do
      node = described_class.parse("PEPTIDE1{[N=Ac].A.G.[C=NH2]}$$$$V2.0").nodes.first
      expect(node.n_cap).to eq("Ac")
      expect(node.c_cap).to eq("NH2")

      node = described_class.parse("PEPTIDE1{[ac].A.G.[am]}$$$$V2.0").nodes.first
      expect(node.n_cap).to eq("Ac")
      expect(node.c_cap).to eq("NH2")
    end

    it "parses a bracketed modification with a terminal cap" do
      node = described_class.parse("PEPTIDE1{[N=Boc].[D-Ala].G.[C=OH]}$$$$V2.0").nodes.first
      expect(node.n_cap).to eq("Boc")
      expect(node.c_cap).to eq("OH")
      expect(node.residues.map(&:code)).to eq(%w[Ala Gly])
      expect(node.residues.map(&:modification)).to eq(["D", nil])
    end

    it "accepts a trailing newline after the version header" do
      node = described_class.parse("PEPTIDE1{H.S}$$$$V2.0\n").nodes.first
      expect(node.residues.map(&:code)).to eq(%w[His Ser])
    end
  end

  describe "nucleic-acid ingest" do
    it "parses a DNA HELM polymer with d(B)P monomers" do
      node = described_class.parse("DNA1{d(A)P.d(G)P.d(C)P.d(T)P}$$$$V2.0").nodes.first
      expect(node).to be_a(AsciiChem::Model::NucleicAcid)
      expect(node.kind).to eq("DNA")
      expect(node.direction).to eq("5->3")
      expect(node.bases.map(&:code)).to eq(%w[A G C T])
      expect(node.bases.map(&:modification)).to eq([nil, nil, nil, nil])
    end

    it "parses a DNA HELM polymer with bare base letters" do
      node = described_class.parse("DNA1{A.G.C.T}$$$$V2.0").nodes.first
      expect(node.kind).to eq("DNA")
      expect(node.bases.map(&:code)).to eq(%w[A G C T])
    end

    it "parses an RNA HELM polymer with R(B)P monomers" do
      node = described_class.parse("RNA1{R(A)P.R(U)P}$$$$V2.0").nodes.first
      expect(node.kind).to eq("RNA")
      expect(node.bases.map(&:code)).to eq(%w[A U])
    end

    it "parses an RNA HELM polymer with bare base letters" do
      node = described_class.parse("RNA1{A.U.G.C}$$$$V2.0").nodes.first
      expect(node.kind).to eq("RNA")
      expect(node.bases.map(&:code)).to eq(%w[A U G C])
    end

    it "accepts monomers without the optional P" do
      node = described_class.parse("DNA1{d(A).d(T)}$$$$V2.0").nodes.first
      expect(node.bases.map(&:code)).to eq(%w[A T])
    end

    it "parses modified bases inside the sugar parentheses" do
      node = described_class.parse("RNA1{R(A)P.R(U(m))P.R(C(m6A))P}$$$$V2.0").nodes.first
      expect(node.bases.map(&:code)).to eq(%w[A U C])
      expect(node.bases.map(&:modification)).to eq([nil, "m", "m6A"])
    end

    it "parses bare modified base letters" do
      node = described_class.parse("DNA1{A.C(m5C)}$$$$V2.0").nodes.first
      expect(node.bases.map(&:code)).to eq(%w[A C])
      expect(node.bases.map(&:modification)).to eq([nil, "m5C"])
    end

    it "parses nucleic-acid terminal caps" do
      node = described_class.parse("DNA1{[N=OH].d(A)P.d(T)P.[C=OH]}$$$$V2.0").nodes.first
      expect(node.n_cap).to eq("OH")
      expect(node.c_cap).to eq("OH")
      expect(node.bases.map(&:code)).to eq(%w[A T])
    end
  end

  describe "write" do
    it "emits canonical one-letter HELM for a peptide formula" do
      formula = AsciiChem.parse("peptide(direction=N->C){His-Ser-Gln}")
      expect(described_class.write(formula)).to eq("PEPTIDE1{H.S.Q}$$$$V2.0")
    end

    it "emits canonical HELM for a bare peptide node" do
      node = AsciiChem.parse("peptide{Ala-Gly}").nodes.first
      expect(described_class.write(node)).to eq("PEPTIDE1{A.G}$$$$V2.0")
    end

    it "emits Sec and Pyl as one-letter HELM monomers" do
      formula = AsciiChem.parse("peptide{Sec-Pyl}")
      expect(described_class.write(formula)).to eq("PEPTIDE1{U.O}$$$$V2.0")
    end

    it "emits canonical DNA HELM with d(B)P monomers" do
      formula = AsciiChem.parse("nucleic[DNA](direction=5->3){A-G-C-T}")
      expect(described_class.write(formula)).to eq("DNA1{d(A)P.d(G)P.d(C)P.d(T)P}$$$$V2.0")
    end

    it "emits canonical RNA HELM with R(B)P monomers" do
      formula = AsciiChem.parse("nucleic[RNA](direction=5->3){A-U-G}")
      expect(described_class.write(formula)).to eq("RNA1{R(A)P.R(U)P.R(G)P}$$$$V2.0")
    end

    it "round-trips writes back through parse" do
      [
        "PEPTIDE1{H.S.Q}$$$$V2.0",
        "PEPTIDE1{[N=Ac].[dA].G.[Ser-NH2].[C=OH]}$$$$V2.0",
        "DNA1{[N=OH].d(A)P.d(G)P.d(C(m5C))P.[C=OH]}$$$$V2.0",
        "RNA1{R(A)P.R(U(m))P.R(G)P}$$$$V2.0"
      ].each do |helm|
        expect(described_class.write(described_class.parse(helm))).to eq(helm)
      end
    end

    it "emits a reversed peptide direction in chemical N->C order" do
      formula = AsciiChem.parse("peptide(direction=C->N){Ala-Gly}")
      helm = described_class.write(formula)
      expect(helm).to eq("PEPTIDE1{G.A}$$$$V2.0")
      back = described_class.parse(helm).nodes.first
      expect(back.direction).to eq("N->C")
      expect(back.residues.map(&:code)).to eq(%w[Gly Ala])
    end

    it "emits peptide terminal caps as [N=...] and [C=...] tokens" do
      formula = AsciiChem.parse("peptide(direction=N->C,N=Ac){Ala}")
      expect(described_class.write(formula)).to eq("PEPTIDE1{[N=Ac].A}$$$$V2.0")

      formula = AsciiChem.parse("peptide(direction=N->C,N=H,C=OH){Ala}")
      expect(described_class.write(formula)).to eq("PEPTIDE1{[N=H].A.[C=OH]}$$$$V2.0")
    end

    it "emits peptide modifications in their bracketed forms" do
      expect(described_class.write(AsciiChem.parse("peptide(direction=N->C){D-Ala}")))
        .to eq("PEPTIDE1{[dA]}$$$$V2.0")
      expect(described_class.write(
               AsciiChem.parse("peptide(direction=N->C){Ac-Ala-Gly-Ala-NH2}")
             )).to eq("PEPTIDE1{[Ac-Ala].G.[Ala-NH2]}$$$$V2.0")
    end

    it "emits a reversed nucleic-acid direction in chemical 5'->3' order" do
      formula = AsciiChem.parse("nucleic[DNA](direction=3->5){A-G-C-T}")
      helm = described_class.write(formula)
      expect(helm).to eq("DNA1{d(T)P.d(C)P.d(G)P.d(A)P}$$$$V2.0")
      back = described_class.parse(helm).nodes.first
      expect(back.direction).to eq("5->3")
      expect(back.bases.map(&:code)).to eq(%w[T C G A])
    end

    it "emits nucleic-acid terminal caps as [N=...] and [C=...] tokens" do
      formula = AsciiChem.parse("nucleic[DNA](direction=5->3,N=OH){A-G}")
      expect(described_class.write(formula)).to eq("DNA1{[N=OH].d(A)P.d(G)P}$$$$V2.0")
    end

    it "emits nucleic-acid modifications inside the sugar parentheses" do
      formula = AsciiChem.parse("nucleic[RNA](direction=5->3){A-U(m)}")
      expect(described_class.write(formula)).to eq("RNA1{R(A)P.R(U(m))P}$$$$V2.0")
    end

    it "round-trips a peptide with caps and modifications through write and parse" do
      source = "peptide(direction=N->C,N=Boc,C=NH2){Ac-Ala-Gly-Ser-OH}"
      helm = described_class.write(AsciiChem.parse(source))
      expect(helm).to eq("PEPTIDE1{[N=Boc].[Ac-Ala].G.[Ser-OH].[C=NH2]}$$$$V2.0")
      expect(described_class.parse(helm).to_text).to eq(source)
    end

    it "rejects a base outside the kind's alphabet" do
      node = AsciiChem::Model::NucleicAcid.new(
        kind: "DNA", direction: "5->3",
        bases: [AsciiChem::Model::NucleicBase.new(code: "U")]
      )
      expect { described_class.write(AsciiChem::Model::Formula.new(nodes: [node])) }
        .to raise_error(AsciiChem::FormatError, /cannot express base "U" in a DNA sequence/)
    end

    it "rejects an empty sequence" do
      node = AsciiChem::Model::Peptide.new(direction: "N->C", residues: [])
      expect { described_class.write(AsciiChem::Model::Formula.new(nodes: [node])) }
        .to raise_error(AsciiChem::FormatError, /at least one peptide residue/)
    end

    it "rejects a formula with more than one node" do
      formula = AsciiChem.parse("peptide{Ala} peptide{Gly}")
      expect { described_class.write(formula) }
        .to raise_error(AsciiChem::FormatError, /exactly one peptide or nucleic-acid node, got 2/)
    end

    it "rejects a non-biologic node" do
      formula = AsciiChem.parse("H_2O")
      expect { described_class.write(formula) }
        .to raise_error(AsciiChem::FormatError, /supports a peptide or nucleic-acid node/)
    end
  end

  describe "positioned rejections" do
    it "rejects a missing $$$$ header terminator" do
      expect { described_class.parse("PEPTIDE1{H.S}") }
        .to raise_error(AsciiChem::ParseError, /offset \d+.*missing the \$\$\$\$ version terminator/)
    end

    it "rejects an unsupported HELM version" do
      expect { described_class.parse("PEPTIDE1{H.S}$$$$V2.1") }
        .to raise_error(AsciiChem::ParseError, /offset 17.*unsupported HELM version "V2.1"/)
    end

    it "rejects multiple polymer sections" do
      expect { described_class.parse("PEPTIDE1{H}|PEPTIDE2{S}$$$$V2.0") }
        .to raise_error(AsciiChem::ParseError, /offset 11.*only a single HELM polymer section/)
    end

    it "rejects an unsupported polymer chemistry" do
      expect { described_class.parse("CHEM1{C}$$$$V2.0") }
        .to raise_error(AsciiChem::ParseError, /offset 0.*unsupported HELM polymer "CHEM1"/)
    end

    it "rejects another PEPTIDE section number" do
      expect { described_class.parse("PEPTIDE2{H.S}$$$$V2.0") }
        .to raise_error(AsciiChem::ParseError, /unsupported HELM polymer "PEPTIDE2"/)
    end

    it "rejects an unknown peptide monomer with its offset" do
      expect { described_class.parse("PEPTIDE1{H.X}$$$$V2.0") }
        .to raise_error(AsciiChem::ParseError, /offset 11.*unknown HELM peptide monomer "X"/)
    end

    it "rejects an unknown D-residue" do
      expect { described_class.parse("PEPTIDE1{[dB]}$$$$V2.0") }
        .to raise_error(AsciiChem::ParseError, /offset 9.*unknown D-residue "\[dB\]"/)
    end

    it "rejects unsupported monomer brackets" do
      expect { described_class.parse("PEPTIDE1{[Xyz].A}$$$$V2.0") }
        .to raise_error(AsciiChem::ParseError, /offset 9.*unsupported HELM peptide monomer "\[Xyz\]"/)
    end

    it "rejects an unsupported bracketed modification" do
      expect { described_class.parse("PEPTIDE1{[Ac-Xyz]}$$$$V2.0") }
        .to raise_error(AsciiChem::ParseError, /offset 9.*unsupported HELM peptide monomer/)
    end

    it "rejects a terminal cap in the wrong position" do
      expect { described_class.parse("PEPTIDE1{A.[N=Ac].G}$$$$V2.0") }
        .to raise_error(AsciiChem::ParseError, /offset 11.*must be the first monomer/)
      expect { described_class.parse("PEPTIDE1{[C=OH].A}$$$$V2.0") }
        .to raise_error(AsciiChem::ParseError, /offset 9.*must be the last monomer/)
    end

    it "rejects a cap-only polymer section" do
      expect { described_class.parse("PEPTIDE1{[N=Ac]}$$$$V2.0") }
        .to raise_error(AsciiChem::ParseError, /offset 9.*contains no residues/)
    end

    it "rejects a wrong sugar prefix in a nucleic polymer" do
      expect { described_class.parse("RNA1{d(A)}$$$$V2.0") }
        .to raise_error(AsciiChem::ParseError, /offset 5.*uses the wrong sugar/)
    end

    it "rejects a DNA monomer with U as a mixed alphabet" do
      expect { described_class.parse("DNA1{d(A)P.d(U)P}$$$$V2.0") }
        .to raise_error(AsciiChem::ParseError, /offset 11.*mixed alphabets.*DNA accepts A, C, G, T/)
    end

    it "rejects an RNA monomer with T as a mixed alphabet" do
      expect { described_class.parse("RNA1{R(T)}$$$$V2.0") }
        .to raise_error(AsciiChem::ParseError, /offset 5.*mixed alphabets.*RNA accepts A, C, G, U/)
    end

    it "rejects whitespace inside a base modification" do
      expect { described_class.parse("RNA1{R(A(m 6))P}$$$$V2.0") }
        .to raise_error(AsciiChem::ParseError, /must not contain whitespace/)
    end

    it "rejects an unsupported nucleic monomer" do
      expect { described_class.parse("DNA1{x(A)}$$$$V2.0") }
        .to raise_error(AsciiChem::ParseError, /offset 5.*unsupported HELM DNA1 monomer "x\(A\)"/)
    end

    it "rejects an empty monomer list" do
      expect { described_class.parse("PEPTIDE1{}$$$$V2.0") }
        .to raise_error(AsciiChem::ParseError, /offset 9.*contains no monomers/)
    end

    it "rejects an empty monomer token" do
      expect { described_class.parse("PEPTIDE1{H..S}$$$$V2.0") }
        .to raise_error(AsciiChem::ParseError, /offset 11.*empty HELM peptide monomer/)
    end

    it "rejects whitespace inside a monomer list" do
      expect { described_class.parse("PEPTIDE1{H. S}$$$$V2.0") }
        .to raise_error(AsciiChem::ParseError, /whitespace is not allowed/)
    end

    it "rejects a missing closing brace" do
      expect { described_class.parse("PEPTIDE1{H.S$$$$V2.0") }
        .to raise_error(AsciiChem::ParseError, /missing '}'/)
    end

    it "rejects trailing content after the polymer body" do
      expect { described_class.parse("PEPTIDE1{H}G$$$$V2.0") }
        .to raise_error(AsciiChem::ParseError, /unexpected content after the HELM polymer body/)
    end
  end

  describe "parse_helm convenience" do
    it "routes through Helm.parse" do
      expect(AsciiChem.parse_helm("PEPTIDE1{H.S}$$$$V2.0").to_text)
        .to eq("peptide(direction=N->C){His-Ser}")
    end
  end

  describe "CLI ingest and egress" do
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

    it "ingests HELM with --from helm" do
      out = run("convert", "-i", "PEPTIDE1{His.Ser.Gln}$$$$V2.0", "--from", "helm", "-t", "text")
      expect(out.strip).to eq("peptide(direction=N->C){His-Ser-Gln}")
    end

    it "ingests nucleic HELM with --from helm" do
      out = run("convert", "-i", "DNA1{d(A)P.d(G)P}$$$$V2.0", "--from", "helm", "-t", "text")
      expect(out.strip).to eq("nucleic(direction=5->3){A-G}")
    end

    it "emits HELM with -t helm" do
      out = run("convert", "-i", "peptide(direction=N->C){His-Ser}", "-t", "helm")
      expect(out.strip).to eq("PEPTIDE1{H.S}$$$$V2.0")
    end

    it "emits nucleic HELM with -t helm" do
      out = run("convert", "-i", "nucleic[DNA](direction=5->3){A-G-C-T}", "-t", "helm")
      expect(out.strip).to eq("DNA1{d(A)P.d(G)P.d(C)P.d(T)P}$$$$V2.0")
    end

    it "exits 1 on malformed HELM with --from helm" do
      capture_stderr do
        expect { AsciiChem::Cli.start(["convert", "-i", "PEPTIDE1{X}$$$$V2.0", "--from", "helm"]) }
          .to raise_error(SystemExit) { |e| expect(e.status).to eq(1) }
      end
    end

    it "exits 2 on unsupported HELM egress with -t helm" do
      capture_stderr do
        expect { AsciiChem::Cli.start(["convert", "-i", "H_2O", "-t", "helm"]) }
          .to raise_error(SystemExit) { |e| expect(e.status).to eq(2) }
      end
    end

    it "emits reversed peptide HELM with -t helm" do
      out = run("convert", "-i", "peptide(direction=C->N){Ala-Gly}", "-t", "helm")
      expect(out.strip).to eq("PEPTIDE1{G.A}$$$$V2.0")
    end

    it "round-trips HELM through the CLI" do
      out = run("convert", "-i", "PEPTIDE1{His.Ser.Gln}$$$$V2.0", "--from", "helm", "-t", "helm")
      expect(out.strip).to eq("PEPTIDE1{H.S.Q}$$$$V2.0")
    end

    def capture_stderr
      original = $stderr
      $stderr = StringIO.new
      yield
    ensure
      $stderr = original
    end
  end
end

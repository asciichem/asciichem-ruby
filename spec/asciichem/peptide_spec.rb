# frozen_string_literal: true

require "spec_helper"
require "digest"
require "yeptris/json"
require "moxml"
require "yaml"
require_relative "../support/conformance_schemas"

RSpec.describe "peptides (grammar v0.14.0)" do
  def parse(source)
    AsciiChem.parse(source)
  end

  def peptide(source)
    parse(source).nodes.first
  end

  describe "parsing" do
    it "parses a peptide sequence with name, direction, and caps" do
      node = peptide("peptide[glucagon](direction=N->C,N=H,C=OH){His-Ser-Gln-Gly}")
      expect(node).to be_a(AsciiChem::Model::Peptide)
      expect(node.name).to eq("glucagon")
      expect(node.direction).to eq("N->C")
      expect(node.n_cap).to eq("H")
      expect(node.c_cap).to eq("OH")
      expect(node.residues.map(&:code)).to eq(%w[His Ser Gln Gly])
      expect(node.residues.map(&:modification)).to eq([nil, nil, nil, nil])
    end

    it "defaults direction to N->C" do
      node = peptide("peptide{His-Ser}")
      expect(node.direction).to eq("N->C")
      expect(node.name).to be_nil
      expect(node.n_cap).to be_nil
      expect(node.c_cap).to be_nil
    end

    it "accepts direction C->N and keeps residue order authored" do
      node = peptide("peptide(direction=C->N){Ala-Gly}")
      expect(node.direction).to eq("C->N")
      expect(node.residues.map(&:code)).to eq(%w[Ala Gly])
      expect(node.n_to_c_residues.map(&:code)).to eq(%w[Gly Ala])
    end

    it "parses D-residues as prefix modifications" do
      node = peptide("peptide[d-Ala-d-Ala](direction=N->C){D-Ala-D-Ala}")
      expect(node.residues.map(&:code)).to eq(%w[Ala Ala])
      expect(node.residues.map(&:modification)).to eq(%w[D D])
      expect(node.residues.first).to eq(
        AsciiChem::Model::PeptideResidue.new(code: "Ala", modification: "D")
      )
    end

    it "parses N-terminal acetylation and C-terminal amidation" do
      node = peptide("peptide(direction=N->C){Ac-Ala-Gly-Ala-NH2}")
      expect(node.residues.map(&:code)).to eq(%w[Ala Gly Ala])
      expect(node.residues.map(&:modification)).to eq(["Ac", nil, "NH2"])
    end

    it "parses every supported prefix and suffix modification" do
      src = "peptide(direction=N->C){D-Ala-L-Ala-Ac-Ala-Boc-Ala-Fmoc-Ala-Ala-OH-Ala-NH2}"
      node = peptide(src)
      expect(node.residues.map(&:modification)).to eq(%w[D L Ac Boc Fmoc OH NH2])
      expect(node.residues.map(&:code)).to all(eq("Ala"))
    end

    it "accepts the 20 standard residues plus Sec and Pyl" do
      codes = %w[Ala Arg Asn Asp Cys Gln Glu Gly His Ile Leu Lys Met Phe Pro Ser Thr Trp Tyr Val Sec Pyl]
      node = peptide("peptide(direction=N->C){#{codes.join('-')}}")
      expect(node.residues.map(&:code)).to eq(codes)
    end

    it "normalises whitespace around separators" do
      node = peptide("peptide(direction=N->C){ His - Ser - Gln }")
      expect(node.residues.map(&:code)).to eq(%w[His Ser Gln])
    end

    it "accepts one-letter residue codes and maps them to three-letter codes" do
      node = peptide("peptide(direction=N->C){H-S-Q-G}")
      expect(node.residues.map(&:code)).to eq(%w[His Ser Gln Gly])
      expect(node.residues.map(&:modification)).to eq([nil, nil, nil, nil])
    end

    it "maps all 22 one-letter codes including Sec (U) and Pyl (O)" do
      source = "peptide{A-R-N-D-C-Q-E-G-H-I-L-K-M-F-P-S-T-W-Y-V-U-O}"
      expected = %w[
        Ala Arg Asn Asp Cys Gln Glu Gly His Ile Leu Lys Met Phe Pro Ser Thr Trp Tyr Val Sec Pyl
      ]
      node = peptide(source)
      expect(node.residues.map(&:code)).to eq(expected)
    end

    it "supports prefix and suffix modifiers on one-letter residues" do
      node = peptide("peptide(direction=N->C){D-Ala-Ac-G-S-NH2-A-U}")
      expect(node.residues.map(&:code)).to eq(%w[Ala Gly Ser Ala Sec])
      expect(node.residues.map(&:modification)).to eq(["D", "Ac", "NH2", nil, nil])
    end

    it "resolves D/L as residues before one-letter tokens and modifiers before three-letter tokens" do
      # D-Ala is the D modification (three-letter residue follows).
      node = peptide("peptide(direction=N->C){D-Ala-G}")
      expect(node.residues.map { |r| [r.code, r.modification] })
        .to eq([%w[Ala D], ["Gly", nil]])

      # D-A-G is Asp-Ala-Gly (one-letter tokens follow).
      node = peptide("peptide(direction=N->C){D-A-G}")
      expect(node.residues.map(&:code)).to eq(%w[Asp Ala Gly])

      node = peptide("peptide(direction=N->C){A-D}")
      expect(node.residues.map(&:code)).to eq(%w[Ala Asp])

      node = peptide("peptide(direction=N->C){L}")
      expect(node.residues.map(&:code)).to eq(%w[Leu])
    end

    it "canonicalises one-letter residue input to three-letter text" do
      expect(parse("peptide{A-G}").to_text).to eq("peptide(direction=N->C){Ala-Gly}")
    end
  end

  describe "validation" do
    it "rejects an unknown residue token naming the token" do
      expect { parse("peptide(direction=N->C){His-Xyz-Gln}") }
        .to raise_error(AsciiChem::ParseError, /unknown peptide residue "Xyz"/)
    end

    it "rejects lowercase residue codes" do
      expect { parse("peptide(direction=N->C){his}") }
        .to raise_error(AsciiChem::ParseError, /unknown peptide residue "his"/)
    end

    it "rejects an unknown direction" do
      expect { parse("peptide(direction=5->3){Ala}") }
        .to raise_error(AsciiChem::ParseError, /peptide direction "5->3" is not supported/)
    end

    it "rejects an unknown parameter key" do
      expect { parse("peptide(direction=N->C,foo=bar){Ala}") }
        .to raise_error(AsciiChem::ParseError, /peptide parameter "foo" is not supported/)
    end

    it "rejects a missing body" do
      expect { parse("peptide(direction=N->C)") }
        .to raise_error(AsciiChem::ParseError, /peptide body is required/)
    end

    it "rejects an empty body" do
      expect { parse("peptide(direction=N->C){}") }
        .to raise_error(AsciiChem::ParseError, /peptide body is required/)
    end

    it "rejects empty residue tokens" do
      expect { parse("peptide(direction=N->C){Ala--Gly}") }
        .to raise_error(AsciiChem::ParseError, /empty residue token/)
      expect { parse("peptide(direction=N->C){Ala-}") }
        .to raise_error(AsciiChem::ParseError, /empty residue token/)
    end

    it "rejects a suffix modifier with no preceding residue" do
      expect { parse("peptide(direction=N->C){NH2-Ala}") }
        .to raise_error(AsciiChem::ParseError, /suffix modifier "NH2" has no preceding residue/)
    end

    it "rejects a prefix modifier with no residue" do
      expect { parse("peptide(direction=N->C){Ala-Ac}") }
        .to raise_error(AsciiChem::ParseError, /modifier "Ac" has no residue/)
    end

    it "rejects stacking two prefix modifiers on one residue" do
      expect { parse("peptide(direction=N->C){D-Ac-Ala}") }
        .to raise_error(AsciiChem::ParseError, /modifier "D" has no residue before "Ac"/)
    end

    it "rejects combining a prefix and a suffix on one residue" do
      expect { parse("peptide(direction=N->C){D-Ala-NH2}") }
        .to raise_error(AsciiChem::ParseError, /already carries modification "D".*"NH2"/)
    end
  end

  describe "canonical Text round-trip" do
    [
      "peptide[glucagon](direction=N->C){His-Ser-Gln-Gly}",
      "peptide[d-Ala-d-Ala](direction=N->C,N=H,C=OH){D-Ala-D-Ala}",
      "peptide(direction=N->C){Ac-Ala-Gly-Ala-NH2}",
      "peptide(direction=C->N){Ala-Gly}",
      "peptide[P](direction=N->C,N=Ac,C=NH2){L-Ala-Boc-Gly-Ala-OH}"
    ].each do |source|
      it "round-trips #{source.inspect}" do
        expect(parse(source).to_text).to eq(source)
      end
    end

    it "normalises authored parameter order to direction, N, C" do
      expect(parse("peptide(C=OH,N=H,direction=N->C){Ala}").to_text)
        .to eq("peptide(direction=N->C,N=H,C=OH){Ala}")
    end

    it "normalises whitespace in the sequence" do
      expect(parse("peptide(direction=N->C){ His - Ser }").to_text)
        .to eq("peptide(direction=N->C){His-Ser}")
    end
  end

  describe "model and wire contract" do
    it "exposes children as empty and labels diagnostics by name" do
      node = peptide("peptide[glucagon](direction=N->C){His-Ser}")
      expect(node.children).to eq([])
      expect(node.diagnostic_label).to eq("Peptide(glucagon)")
      expect(peptide("peptide{Ala}").diagnostic_label).to eq("Peptide(unnamed)")
    end

    it "emits the v1 peptide wire shape" do
      json = Yeptris::JSON.load(
        parse("peptide[glucagon](direction=N->C,N=H,C=OH){D-Ala-Gly-NH2}").to_model_json
      )
      node = json.dig("nodes", 0)
      expect(node).to include(
        "type" => "peptide", "name" => "glucagon", "direction" => "N->C",
        "N" => "H", "C" => "OH"
      )
      expect(node["residues"]).to eq(
        [{ "code" => "Ala", "modification" => "D" }, { "code" => "Gly", "modification" => "NH2" }]
      )
    end

    it "omits absent optional fields" do
      node = Yeptris::JSON.load(parse("peptide{His-Ser}").to_model_json).dig("nodes", 0)
      expect(node.keys).to contain_exactly("type", "direction", "residues")
      expect(node["residues"]).to eq([{ "code" => "His" }, { "code" => "Ser" }])
    end

    it "round-trips losslessly through model JSON" do
      [
        "peptide[glucagon](direction=N->C){His-Ser-Gln-Gly}",
        "peptide[d-Ala-d-Ala](direction=N->C,N=H,C=OH){D-Ala-D-Ala}",
        "peptide(direction=C->N){Ac-Ala-Gly-NH2}"
      ].each do |source|
        restored = AsciiChem.from_model_json(parse(source).to_model_json)
        expect(restored.to_text).to eq(source)
        expect(restored).to eq(parse(source))
      end
    end

    it "validates emitted model JSON against the vendored v1 schemas" do
      [
        "peptide[glucagon](direction=N->C){His-Ser-Gln}",
        "peptide[d-Ala-d-Ala](direction=C->N,N=H,C=OH){D-Ala-Gly-NH2}"
      ].each do |source|
        tree = Yeptris::JSON.load(parse(source).to_model_json)
        expect(ConformanceSchemas.validate(tree)).to be_empty, source
      end
    end

    it "validates the vendored peptide example against the schema" do
      example = YAML.safe_load_file(
        File.expand_path("../schemas/examples/21-peptide.yaml", __dir__), aliases: true
      )
      expect(ConformanceSchemas.validate(example)).to be_empty
    end
  end

  describe "renderers" do
    let(:source) { "peptide[glucagon](direction=N->C,N=H,C=OH){D-Ala-Gly-NH2}" }

    it "renders MathML sequence typography with caps and modifications" do
      xml = parse(source).to_mathml
      expect { Moxml.parse(xml) }.not_to raise_error
      expect(xml).to include('<mi mathvariant="normal">peptide</mi>')
      expect(xml).to include("<mtext>glucagon</mtext>")
      expect(xml).to include("<mtext>H</mtext>", "<mtext>D-Ala</mtext>",
                             "<mtext>Gly-NH2</mtext>", "<mtext>OH</mtext>")
    end

    it "typesets residues in N->C order even when the spelling is C->N" do
      xml = parse("peptide(direction=C->N){Ala-Gly}").to_mathml
      expect(xml.index("Gly")).to be < xml.index("Ala")
    end

    it "renders HTML sequence typography with caps" do
      html = parse(source).to_html
      expect(html).to include('class="asciichem-peptide"')
      expect(html).to include("H-D-Ala-Gly-NH2-OH")
    end

    it "renders LaTeX sequence typography with caps" do
      tex = parse(source).to_latex
      expect(tex).to include("\\text{peptide}")
      expect(tex).to include("[glucagon]")
      expect(tex).to include("H-D-Ala-Gly-NH2-OH")
    end

    it "renders linear SVG sequence letter rows" do
      svg = parse(source).to_svg
      expect(svg).to include("<svg")
      expect(svg).to include("H-D-Ala-Gly-NH2-OH")
    end

    it "renders structural SVG via the linear fallback" do
      svg = parse(source).to_structural_svg
      expect(svg).to include("<svg")
      expect(svg).to include("H-D-Ala-Gly-NH2-OH")
    end

    it "renders JATS without raising" do
      expect { parse(source).to_jats }.not_to raise_error
    end
  end

  describe "CML round-trip" do
    [
      "peptide[glucagon](direction=N->C){His-Ser-Gln-Gly}",
      "peptide[d-Ala-d-Ala](direction=N->C,N=H,C=OH){D-Ala-D-Ala}",
      "peptide(direction=C->N){Ac-Ala-Gly-NH2}"
    ].each do |source|
      it "round-trips #{source.inspect} via the aci: extension channel" do
        expect(AsciiChem::Cml.parse(parse(source).to_cml).to_text).to eq(source)
      end
    end

    it "rides the aci:peptide channel" do
      xml = parse("peptide(direction=N->C){Ala}").to_cml
      expect(xml).to include("<aci:peptide")
    end
  end

  describe "linter" do
    it "passes a well-formed peptide" do
      diagnostics = AsciiChem::Linter.run(parse("peptide(direction=N->C){D-Ala-Gly-NH2}"))
      expect(diagnostics.select { |d| d.severity == :error }).to be_empty
    end

    it "reports an unknown residue code on a directly constructed model" do
      node = AsciiChem::Model::Peptide.new(
        name: "bad", direction: "N->C",
        residues: [AsciiChem::Model::PeptideResidue.new(code: "Xyz")]
      )
      formula = AsciiChem::Model::Formula.new(nodes: [node])
      errors = AsciiChem::Linter.run(formula).select { |d| d.severity == :error }
      expect(errors.map(&:message))
        .to include(/peptide bad has unknown residue code "Xyz"/)
    end

    it "does not crash other checks on a peptide node" do
      expect { AsciiChem::Linter.run(parse("peptide(direction=N->C){Ala-Gly}")) }.not_to raise_error
    end
  end

  describe "identity posture" do
    let(:stub_bin) { File.expand_path('../fixtures/inchi/stub-inchi-1', __dir__) }

    it "returns a sequence-level identity with the canonical HELM" do
      node = peptide("peptide(direction=N->C){Ala-Gly}")
      identity = AsciiChem::Inchi.identity_for(node)
      expect(identity.sequence_sha256)
        .to eq(Digest::SHA256.hexdigest("peptide(direction=N->C){Ala-Gly}"))
      expect(identity.helm).to eq("PEPTIDE1{A.G}$$$$V2.0")
      expect(identity.inchi).to be_nil
    end

    it "expands to a structure and derives InChI with expand: true" do
      node = peptide("peptide(direction=N->C){Ala-Gly}")
      engine = AsciiChem::Inchi::BinaryEngine.new(bin: stub_bin)
      identity = AsciiChem::Inchi.identity_for(node, engine: engine, expand: true)
      expect(identity.inchi)
        .to eq("InChI=1S/C5H10N2O3/c1-3(6)5(10)7-2-4(8)9/h3H,2,6H2,1H3,(H,7,10)(H,8,9)/t3-/m0/s1")
      expect(identity.inchikey).to eq("CXISPYVYMQWFLE-VKHMYHEASA-N")
      expect(identity.helm).to eq("PEPTIDE1{A.G}$$$$V2.0")
    end
  end
end

# frozen_string_literal: true

require "spec_helper"
require "digest"
require "yeptris/json"
require "moxml"
require "yaml"
require_relative "../support/conformance_schemas"

RSpec.describe "nucleic acids (grammar v0.14.0)" do
  def parse(source)
    AsciiChem.parse(source)
  end

  def nucleic(source)
    parse(source).nodes.first
  end

  describe "parsing" do
    it "parses a DNA sequence with name, direction, and caps" do
      node = nucleic("nucleic[DNA](direction=5->3){A-G-C-T}")
      expect(node).to be_a(AsciiChem::Model::NucleicAcid)
      expect(node.name).to eq("DNA")
      expect(node.kind).to eq("DNA")
      expect(node.direction).to eq("5->3")
      expect(node.bases.map(&:code)).to eq(%w[A G C T])
      expect(node.bases.map(&:modification)).to eq([nil, nil, nil, nil])
    end

    it "defaults direction to 5->3" do
      node = nucleic("nucleic{A-G-C-T}")
      expect(node.direction).to eq("5->3")
      expect(node.name).to be_nil
      expect(node.n_cap).to be_nil
      expect(node.c_cap).to be_nil
      expect(node.kind).to eq("DNA")
    end

    it "parses an RNA sequence with caps" do
      node = nucleic("nucleic[RNA](direction=5->3,N=OH,C=OH){A-U-G-C}")
      expect(node.kind).to eq("RNA")
      expect(node.n_cap).to eq("OH")
      expect(node.c_cap).to eq("OH")
    end

    it "parses base modifications and keeps the authored modifier" do
      node = nucleic("nucleic[siRNA](direction=5->3){A-U-G-C(m6A)-A}")
      expect(node.kind).to eq("RNA")
      expect(node.bases.map(&:code)).to eq(%w[A U G C A])
      expect(node.bases[3].modification).to eq("m6A")
      expect(node.bases[3]).to eq(
        AsciiChem::Model::NucleicBase.new(code: "C", modification: "m6A")
      )
    end

    it "trims whitespace inside a modification" do
      node = nucleic("nucleic(direction=5->3){A-C( m6A )-G}")
      expect(node.bases[1].modification).to eq("m6A")
    end

    it "accepts direction 3->5 and keeps base order authored" do
      node = nucleic("nucleic(direction=3->5){A-U-G}")
      expect(node.direction).to eq("3->5")
      expect(node.bases.map(&:code)).to eq(%w[A U G])
      expect(node.five_to_three_bases.map(&:code)).to eq(%w[G U A])
    end

    it "normalises whitespace around separators" do
      node = nucleic("nucleic(direction=5->3){ A - G - C - T }")
      expect(node.bases.map(&:code)).to eq(%w[A G C T])
    end
  end

  describe "kind inference" do
    it "infers RNA from a name containing RNA (case-insensitively)" do
      expect(nucleic("nucleic[siRNA](direction=5->3){A-U-G}").kind).to eq("RNA")
      expect(nucleic("nucleic[mRNA]{A-G-C}").kind).to eq("RNA")
      expect(nucleic("nucleic[rna]{A-G-C}").kind).to eq("RNA")
    end

    it "infers DNA from a name containing DNA (case-insensitively)" do
      expect(nucleic("nucleic[DNA](direction=5->3){A-G-C}").kind).to eq("DNA")
      expect(nucleic("nucleic[antisense-DNA]{A-G-C}").kind).to eq("DNA")
      expect(nucleic("nucleic[dna]{A-G-C}").kind).to eq("DNA")
    end

    it "infers DNA from a T base and RNA from a U base" do
      expect(nucleic("nucleic{A-G-C-T}").kind).to eq("DNA")
      expect(nucleic("nucleic{A-G-C-U}").kind).to eq("RNA")
    end

    it "defaults to DNA when the bases are ambiguous" do
      expect(nucleic("nucleic{A-G-C}").kind).to eq("DNA")
    end

    it "lets the name override base inference" do
      expect(nucleic("nucleic[RNA]{A-G-C}").kind).to eq("RNA")
      expect(nucleic("nucleic[DNA]{A-G-C}").kind).to eq("DNA")
    end
  end

  describe "validation" do
    it "rejects T in an RNA sequence as a mixed alphabet" do
      expect { parse("nucleic[RNA](direction=5->3){A-U-G-T}") }
        .to raise_error(AsciiChem::ParseError, /mixed alphabets.*RNA accepts A, C, G, U/)
    end

    it "rejects U in a DNA sequence as a mixed alphabet" do
      expect { parse("nucleic[DNA](direction=5->3){A-G-C-U}") }
        .to raise_error(AsciiChem::ParseError, /mixed alphabets.*DNA accepts A, C, G, T/)
    end

    it "rejects mixed T and U in an unnamed sequence" do
      expect { parse("nucleic{A-G-C-T-U}") }
        .to raise_error(AsciiChem::ParseError, /mixed alphabets/)
    end

    it "rejects an unknown base token" do
      expect { parse("nucleic(direction=5->3){A-X-G}") }
        .to raise_error(AsciiChem::ParseError, /invalid nucleic acid base token "X"/)
    end

    it "rejects lowercase bases" do
      expect { parse("nucleic(direction=5->3){a-g-c-t}") }
        .to raise_error(AsciiChem::ParseError, /invalid nucleic acid base token "a"/)
    end

    it "rejects an empty modification" do
      expect { parse("nucleic(direction=5->3){A-C()-G}") }
        .to raise_error(AsciiChem::ParseError, /invalid nucleic acid base token "C\(\)"/)
    end

    it "rejects an unknown direction" do
      expect { parse("nucleic(direction=N->C){A-G-C-T}") }
        .to raise_error(AsciiChem::ParseError, /nucleic direction "N->C" is not supported/)
    end

    it "rejects an unknown parameter key" do
      expect { parse("nucleic(direction=5->3,foo=bar){A-G-C-T}") }
        .to raise_error(AsciiChem::ParseError, /nucleic parameter "foo" is not supported/)
    end

    it "rejects a missing body" do
      expect { parse("nucleic[DNA](direction=5->3)") }
        .to raise_error(AsciiChem::ParseError, /nucleic body is required/)
    end

    it "rejects an empty body" do
      expect { parse("nucleic[DNA](direction=5->3){}") }
        .to raise_error(AsciiChem::ParseError, /nucleic body is required/)
    end

    it "rejects empty base tokens" do
      expect { parse("nucleic(direction=5->3){A--G}") }
        .to raise_error(AsciiChem::ParseError, /empty base token/)
      expect { parse("nucleic(direction=5->3){A-G-}") }
        .to raise_error(AsciiChem::ParseError, /empty base token/)
    end
  end

  describe "canonical Text round-trip" do
    [
      "nucleic[DNA](direction=5->3){A-G-C-T}",
      "nucleic[RNA](direction=5->3,N=OH,C=OH){A-U-G-C}",
      "nucleic[siRNA](direction=5->3){A-U-G-C(m6A)-A}",
      "nucleic(direction=3->5){A-U-G}"
    ].each do |source|
      it "round-trips #{source.inspect}" do
        expect(parse(source).to_text).to eq(source)
      end
    end

    it "always emits the direction parameter" do
      expect(parse("nucleic{A-G-C-T}").to_text).to eq("nucleic(direction=5->3){A-G-C-T}")
    end

    it "normalises authored parameter order to direction, N, C" do
      expect(parse("nucleic(C=OH,N=OH,direction=5->3){A-U}").to_text)
        .to eq("nucleic(direction=5->3,N=OH,C=OH){A-U}")
    end

    it "normalises whitespace in the sequence and modification" do
      expect(parse("nucleic(direction=5->3){ A - C( m6A ) }").to_text)
        .to eq("nucleic(direction=5->3){A-C(m6A)}")
    end
  end

  describe "model and wire contract" do
    it "exposes children as empty and labels diagnostics by name" do
      node = nucleic("nucleic[DNA](direction=5->3){A-G-C-T}")
      expect(node.children).to eq([])
      expect(node.diagnostic_label).to eq("NucleicAcid(DNA)")
      expect(nucleic("nucleic{A-G}").diagnostic_label).to eq("NucleicAcid(unnamed)")
    end

    it "emits the v1 nucleic-acid wire shape" do
      json = Yeptris::JSON.load(
        parse("nucleic[siRNA](direction=3->5,N=OH,C=OH){A-U-G-C(m6A)}").to_model_json
      )
      node = json.dig("nodes", 0)
      expect(node).to include(
        "type" => "nucleic-acid", "name" => "siRNA", "kind" => "RNA",
        "direction" => "3->5", "N" => "OH", "C" => "OH"
      )
      expect(node["bases"]).to eq(
        [{ "code" => "A" }, { "code" => "U" }, { "code" => "G" }, { "code" => "C", "modification" => "m6A" }]
      )
    end

    it "omits absent optional fields" do
      node = Yeptris::JSON.load(parse("nucleic{A-G-C-T}").to_model_json).dig("nodes", 0)
      expect(node.keys).to contain_exactly("type", "kind", "direction", "bases")
      expect(node["kind"]).to eq("DNA")
    end

    it "round-trips losslessly through model JSON" do
      [
        "nucleic[DNA](direction=5->3){A-G-C-T}",
        "nucleic[RNA](direction=5->3,N=OH,C=OH){A-U-G-C}",
        "nucleic[siRNA](direction=3->5){A-U-G-C(m6A)-A}"
      ].each do |source|
        restored = AsciiChem.from_model_json(parse(source).to_model_json)
        expect(restored.to_text).to eq(source)
        expect(restored).to eq(parse(source))
      end
    end

    it "validates emitted model JSON against the vendored v1 schemas" do
      [
        "nucleic[DNA](direction=5->3){A-G-C-T}",
        "nucleic[siRNA](direction=3->5,N=OH,C=OH){A-U-G-C(m6A)}"
      ].each do |source|
        tree = Yeptris::JSON.load(parse(source).to_model_json)
        expect(ConformanceSchemas.validate(tree)).to be_empty, source
      end
    end

    it "validates the vendored nucleic-acid example against the schema" do
      example = YAML.safe_load_file(
        File.expand_path("../schemas/examples/22-nucleic-acid.yaml", __dir__), aliases: true
      )
      expect(ConformanceSchemas.validate(example)).to be_empty
    end
  end

  describe "renderers" do
    let(:source) { "nucleic[siRNA](direction=5->3,N=OH,C=OH){A-U-G-C(m6A)}" }

    it "renders MathML sequence typography with caps and modifications" do
      xml = parse(source).to_mathml
      expect { Moxml.parse(xml) }.not_to raise_error
      expect(xml).to include('<mi mathvariant="normal">nucleic</mi>')
      expect(xml).to include("<mtext>siRNA</mtext>")
      expect(xml).to include("<mtext>OH</mtext>", "<mtext>A</mtext>",
                             "<mtext>C(m6A)</mtext>")
    end

    it "typesets bases in 5'->3' order even when the spelling is 3->5" do
      xml = parse("nucleic(direction=3->5){A-U-G}").to_mathml
      expect(xml.index("G")).to be < xml.index("A")
    end

    it "renders HTML sequence typography with caps" do
      html = parse(source).to_html
      expect(html).to include('class="asciichem-nucleic-acid"')
      expect(html).to include("OH-A-U-G-C(m6A)-OH")
    end

    it "renders LaTeX sequence typography with caps" do
      tex = parse(source).to_latex
      expect(tex).to include("\\text{nucleic}")
      expect(tex).to include("[siRNA]")
      expect(tex).to include("OH-A-U-G-\\text{C(m6A)}-OH")
    end

    it "renders linear SVG sequence letter rows" do
      svg = parse(source).to_svg
      expect(svg).to include("<svg")
      expect(svg).to include("OH-A-U-G-C(m6A)-OH")
    end

    it "renders structural SVG via the linear fallback" do
      svg = parse(source).to_structural_svg
      expect(svg).to include("<svg")
      expect(svg).to include("OH-A-U-G-C(m6A)-OH")
    end

    it "renders JATS without raising" do
      expect { parse(source).to_jats }.not_to raise_error
    end
  end

  describe "CML round-trip" do
    [
      "nucleic[DNA](direction=5->3){A-G-C-T}",
      "nucleic[RNA](direction=5->3,N=OH,C=OH){A-U-G-C}",
      "nucleic[siRNA](direction=3->5){A-U-G-C(m6A)-A}"
    ].each do |source|
      it "round-trips #{source.inspect} via the aci: extension channel" do
        expect(AsciiChem::Cml.parse(parse(source).to_cml).to_text).to eq(source)
      end
    end

    it "rides the aci:nucleic-acid channel" do
      xml = parse("nucleic[DNA](direction=5->3){A-G-C-T}").to_cml
      expect(xml).to include("<aci:nucleic-acid")
    end
  end

  describe "linter" do
    it "passes a well-formed nucleic acid" do
      diagnostics = AsciiChem::Linter.run(parse("nucleic[DNA](direction=5->3){A-G-C-T}"))
      expect(diagnostics.select { |d| d.severity == :error }).to be_empty
    end

    it "reports a base not allowed by the kind on a directly constructed model" do
      node = AsciiChem::Model::NucleicAcid.new(
        name: "bad", kind: "RNA", direction: "5->3",
        bases: [AsciiChem::Model::NucleicBase.new(code: "T")]
      )
      formula = AsciiChem::Model::Formula.new(nodes: [node])
      errors = AsciiChem::Linter.run(formula).select { |d| d.severity == :error }
      expect(errors.map(&:message))
        .to include(/nucleic-acid bad does not accept base T \(mixed alphabets: RNA accepts A, C, G, U\)/)
    end

    it "reports an unknown kind and invalid base on a directly constructed model" do
      node = AsciiChem::Model::NucleicAcid.new(
        name: "odd", kind: "PNA", direction: "5->3",
        bases: [AsciiChem::Model::NucleicBase.new(code: "A")]
      )
      formula = AsciiChem::Model::Formula.new(nodes: [node])
      errors = AsciiChem::Linter.run(formula).select { |d| d.severity == :error }
      expect(errors.map(&:message))
        .to include(/nucleic-acid odd has unknown kind "PNA"/)
    end

    it "does not crash other checks on a nucleic-acid node" do
      expect { AsciiChem::Linter.run(parse("nucleic[DNA](direction=5->3){A-G-C-T}")) }.not_to raise_error
    end
  end

  describe "identity posture" do
    let(:stub_bin) { File.expand_path('../fixtures/inchi/stub-inchi-1', __dir__) }

    it "returns a sequence-level identity with the canonical HELM" do
      node = nucleic("nucleic[DNA](direction=5->3){A-G-C-T}")
      identity = AsciiChem::Inchi.identity_for(node)
      expect(identity.sequence_sha256)
        .to eq(Digest::SHA256.hexdigest("nucleic[DNA](direction=5->3){A-G-C-T}"))
      expect(identity.helm).to eq("DNA1{d(A)P.d(G)P.d(C)P.d(T)P}$$$$V2.0")
      expect(identity.inchi).to be_nil
    end

    it "expands unmodified bases and derives InChI with expand: true" do
      node = nucleic("nucleic[DNA]{A-G}")
      engine = AsciiChem::Inchi::BinaryEngine.new(bin: stub_bin)
      identity = AsciiChem::Inchi.identity_for(node, engine: engine, expand: true)
      expect(identity.inchi)
        .to eq("InChI=1S/C20H25N10O9P/c21-16-14-17(24-5-23-16)29(6-25-14)13-2-9(10(3-31)37-13)" \
               "39-40(34,35)36-4-11-8(32)1-12(38-11)30-7-26-15-18(30)27-20(22)28-19(15)33" \
               "/h5-13,31-32H,1-4H2,(H,34,35)(H2,21,23,24)(H3,22,27,28,33)" \
               "/t8-,9-,10+,11+,12+,13+/m0/s1")
      expect(identity.inchikey).to eq("HCGVHZGSMKEALA-LSUSWQKBSA-N")
    end

    it "rejects expansion of a modified base" do
      node = nucleic("nucleic[DNA]{A-G}")
      node.bases.first.modification = "m6A"
      engine = AsciiChem::Inchi::BinaryEngine.new(bin: stub_bin)
      expect do
        AsciiChem::Inchi.identity_for(node, engine: engine, expand: true)
      end.to raise_error(AsciiChem::Error, /modified base/)
    end
  end
end

# frozen_string_literal: true

require "spec_helper"
require "digest"
require "yeptris/json"
require "moxml"
require "yaml"
require_relative "../support/conformance_schemas"

RSpec.describe "polymers (grammar v0.14.0)" do
  def parse(source)
    AsciiChem.parse(source)
  end

  def polymer(source)
    parse(source).nodes.first
  end

  describe "parsing" do
    it "parses a single repeat-unit polymer with params" do
      node = polymer("polymer[PE](n=1000,head=H,tail=H){CH_2-CH_2}")
      expect(node).to be_a(AsciiChem::Model::Polymer)
      expect(node.name).to eq("PE")
      expect(node.params).to eq("n" => "1000", "head" => "H", "tail" => "H")
      expect(node.params.keys).to eq(%w[n head tail])
      expect(node.blocks.length).to eq(1)
      block = node.blocks.first
      expect(block.name).to be_nil
      expect(block.count).to be_nil
      expect(block.nodes).to eq(parse("CH_2-CH_2").nodes)
    end

    it "parses a polymer without a name or params" do
      node = polymer("polymer{CH_2-CH_2}")
      expect(node.name).to be_nil
      expect(node.params).to eq({})
      expect(node.blocks.length).to eq(1)
    end

    it "keeps authored params order and does not synthesize defaults" do
      node = polymer("polymer[PEG](tail=OH,n=45){CH_2-CH_2-O}")
      expect(node.params.keys).to eq(%w[tail n])
      expect(node.params).to eq("tail" => "OH", "n" => "45")
    end

    it "accepts every authorable parameter key" do
      src = "polymer[P](n=10,head=H,tail=OH,dispersity=1.1,tacticity=atactic,type=block,ratio=1:1){CH_2-CH_2}"
      expect(polymer(src).params).to eq(
        "n" => "10", "head" => "H", "tail" => "OH", "dispersity" => "1.1",
        "tacticity" => "atactic", "type" => "block", "ratio" => "1:1"
      )
    end

    it "parses block copolymers split on the adduct connective at brace depth 0" do
      src = "polymer[PS-b-PMMA](n=2){block[PS](n=100){CH_2-CH(C_6H_5)} . block[PMMA](n=200){CH_2-C(CH_3)(CO_2CH_3)}}"
      node = polymer(src)
      expect(node.blocks.length).to eq(2)
      expect(node.blocks.map(&:name)).to eq(%w[PS PMMA])
      expect(node.blocks.map(&:count)).to eq(%w[100 200])
      expect(node.blocks.first.nodes).to eq(parse("CH_2-CH(C_6H_5)").nodes)
    end

    it "parses a multiline block-copolymer body" do
      src = "polymer[PS-b-PMMA](n=2){\n  block[PS](n=100){CH_2-CH_2} . block[PMMA](n=200){CH_2-CH_3}\n}"
      node = polymer(src)
      expect(node.blocks.map(&:name)).to eq(%w[PS PMMA])
    end

    it "parses a block list inside nested repeat-unit braces without splitting them" do
      src = "polymer[A](n=2){block[A1](n=5){(CH_2)_2} . block[A2](n=6){CH(Cl)}}"
      node = polymer(src)
      expect(node.blocks.map(&:name)).to eq(%w[A1 A2])
      expect(node.blocks.first.nodes).to eq(parse("(CH_2)_2").nodes)
    end

    it "parses a single named block without splitting" do
      node = polymer("polymer[PE](n=3){block[PS](n=100){CH_2-CH_2}}")
      expect(node.blocks.length).to eq(1)
      expect(node.blocks.first.name).to eq("PS")
      expect(node.blocks.first.count).to eq("100")
    end

    it "keeps an authored block count for the linter to judge" do
      node = polymer("polymer[PE](n=3){block[PS](n=x){CH_2-CH_2}}")
      expect(node.blocks.first.count).to eq("x")
    end
  end

  describe "parameter and body validation" do
    it "rejects an unknown outer parameter key" do
      expect { parse("polymer[PE](n=10,foo=bar){CH_2-CH_2}") }
        .to raise_error(AsciiChem::ParseError, /polymer parameter "foo" is not supported/)
    end

    it "rejects a malformed parameter (missing =)" do
      expect { parse("polymer[PE](n){CH_2-CH_2}") }
        .to raise_error(AsciiChem::ParseError, /polymer parameter "n" must be written as key=value/)
    end

    it "rejects an empty parameter value" do
      expect { parse("polymer[PE](head=){CH_2-CH_2}") }
        .to raise_error(AsciiChem::ParseError, /polymer parameter "head" has an empty value/)
    end

    it "rejects a missing body" do
      expect { parse("polymer[PE](n=10)") }
        .to raise_error(AsciiChem::ParseError, /polymer body is required/)
    end

    it "rejects an empty body" do
      expect { parse("polymer[PE](n=10){}") }
        .to raise_error(AsciiChem::ParseError, /polymer body is required/)
    end

    it "rejects an invalid repeat-unit fragment" do
      expect { parse("polymer[PE](n=10){H_(}") }
        .to raise_error(AsciiChem::ParseError)
    end

    it "rejects a malformed block" do
      expect { parse("polymer[PE](n=2){blockX{CH_2}}") }
        .to raise_error(AsciiChem::ParseError, /malformed polymer block/)
    end

    it "rejects an unknown block parameter key" do
      expect { parse("polymer[PE](n=2){block[PS](m=1){CH_2}}") }
        .to raise_error(AsciiChem::ParseError, /polymer block parameter "m" is not supported/)
    end

    it "rejects an empty block in the block list" do
      expect { parse("polymer[PE](n=2){block[PS](n=1){CH_2} .  . block[PT](n=1){CH_3}}") }
        .to raise_error(AsciiChem::ParseError, /empty block/)
    end

    it "rejects a malformed block body" do
      expect { parse("polymer[PE](n=2){block[PS](n=1){H_(}}") }
        .to raise_error(AsciiChem::ParseError)
    end
  end

  describe "canonical Text round-trip" do
    [
      "polymer[PE](n=1000,head=H,tail=H){CH_2-CH_2}",
      "polymer[PEG](n=45,head=CH_3,tail=OH){CH_2-CH_2-O}",
      "polymer[PVC](n=800){CH_2-CH(Cl)}",
      "polymer[PS-b-PMMA](n=2){block[PS](n=100){CH_2-CH(C_6H_5)} . block[PMMA](n=200){CH_2-C(CH_3)(CO_2CH_3)}}",
      "polymer[PE](n=3){block[PS](n=100){CH_2-CH_2}}",
      "polymer[PE]{CH_2-CH_2}",
      "H_2O polymer[PE](n=10){CH_2-CH_2}"
    ].each do |source|
      it "round-trips #{source.inspect}" do
        expect(parse(source).to_text).to eq(source)
      end
    end

    it "emits params in canonical order regardless of authored order" do
      expect(parse("polymer[PEG](tail=OH,n=45,head=CH_3){CH_2-CH_2-O}").to_text)
        .to eq("polymer[PEG](n=45,head=CH_3,tail=OH){CH_2-CH_2-O}")
    end

    it "omits [name] and (params) when absent" do
      expect(parse("polymer[PE]{CH_2-CH_2}").to_text).to eq("polymer[PE]{CH_2-CH_2}")
      expect(parse("polymer(n=5){CH_2-CH_2}").to_text).to eq("polymer(n=5){CH_2-CH_2}")
      expect(parse("polymer{CH_2-CH_2}").to_text).to eq("polymer{CH_2-CH_2}")
    end

    it "normalises body whitespace" do
      expect(parse("polymer[PE](n=10){ CH_2-CH_2 }").to_text).to eq("polymer[PE](n=10){CH_2-CH_2}")
    end
  end

  describe "model and wire contract" do
    it "exposes children as empty so linters skip repeat units" do
      expect(polymer("polymer[PE](n=10){CH_2-CH_2}").children).to eq([])
    end

    it "labels diagnostics with the polymer name" do
      expect(polymer("polymer[PE](n=10){CH_2-CH_2}").diagnostic_label).to eq("Polymer(PE)")
      expect(polymer("polymer(n=10){CH_2-CH_2}").diagnostic_label).to eq("Polymer(unnamed)")
    end

    it "emits the v1 polymer wire shape" do
      json = Yeptris::JSON.load(parse("polymer[PE](n=1000,head=H,tail=H){CH_2-CH_2}").to_model_json)
      node = json.dig("nodes", 0)
      expect(node).to include(
        "type" => "polymer", "name" => "PE",
        "params" => { "n" => "1000", "head" => "H", "tail" => "H" }
      )
      expect(node["blocks"].length).to eq(1)
      expect(node["blocks"].first).not_to have_key("name")
      expect(node["blocks"].first).not_to have_key("count")
      expect(node["blocks"].first["nodes"].first["type"]).to eq("molecule")
    end

    it "omits params when none are authored" do
      node = Yeptris::JSON.load(parse("polymer{CH_2-CH_2}").to_model_json).dig("nodes", 0)
      expect(node).not_to have_key("params")
      expect(node).not_to have_key("name")
    end

    it "emits block names and counts" do
      json = Yeptris::JSON.load(
        parse("polymer[PS-b-PMMA](n=2){block[PS](n=100){CH_2-CH_2} . block[PMMA](n=200){CH_2-CH_3}}").to_model_json
      )
      blocks = json.dig("nodes", 0, "blocks")
      expect(blocks.map { |block| [block["name"], block["count"]] }).to eq([%w[PS 100], %w[PMMA 200]])
    end

    it "round-trips losslessly through model JSON" do
      [
        "polymer[PE](n=1000,head=H,tail=H){CH_2-CH_2}",
        "polymer[PS-b-PMMA](n=2){block[PS](n=100){CH_2-CH(C_6H_5)} . block[PMMA](n=200){CH_2-C(CH_3)(CO_2CH_3)}}",
        "polymer[PE]{CH_2-CH_2}",
        "H_2O polymer[PE](n=10){CH_2-CH_2}"
      ].each do |source|
        restored = AsciiChem.from_model_json(parse(source).to_model_json)
        expect(restored.to_text).to eq(source)
        expect(restored).to eq(parse(source))
      end
    end

    it "validates emitted model JSON against the vendored v1 schemas" do
      [
        "polymer[PE](n=1000,head=H,tail=H){CH_2-CH_2}",
        "polymer[PS-b-PMMA](n=2){block[PS](n=100){CH_2-CH(C_6H_5)} . block[PMMA](n=200){CH_2-C(CH_3)(CO_2CH_3)}}",
        "polymer[PE]{CH_2-CH_2}"
      ].each do |source|
        tree = Yeptris::JSON.load(parse(source).to_model_json)
        expect(ConformanceSchemas.validate(tree)).to be_empty, source
      end
    end

    it "validates the vendored polymer example against the schema" do
      example = YAML.safe_load_file(
        File.expand_path("../schemas/examples/20-polymer.yaml", __dir__), aliases: true
      )
      expect(ConformanceSchemas.validate(example)).to be_empty
    end
  end

  describe "renderers" do
    let(:source) { "polymer[PE](n=1000,head=H,tail=H){CH_2-CH_2}" }

    it "renders MathML repeat-unit bracket notation with a subscript" do
      xml = parse(source).to_mathml
      expect { Moxml.parse(xml) }.not_to raise_error
      expect(xml).to include('<mi mathvariant="normal">polymer</mi>')
      expect(xml).to include("<mtext>PE</mtext>")
      expect(xml).to include("<msub>")
      expect(xml).to include("<mn>1000</mn>")
    end

    it "renders MathML blocks joined by the adduct connective" do
      xml = parse("polymer[PS-b-PMMA](n=2){block[PS](n=100){CH_2-CH_2} . block[PMMA](n=200){CH_2-CH_3}}").to_mathml
      expect(xml).to include("·")
      expect(xml).to include("<mn>100</mn>", "<mn>200</mn>")
    end

    it "typesets unknown n as an identifier subscript" do
      xml = parse("polymer[PE](n=unknown){CH_2-CH_2}").to_mathml
      expect(xml).to include("<msub>")
      expect(xml).to include('<mi mathvariant="normal">unknown</mi>')
    end

    it "renders HTML bracket notation with a subscript" do
      html = parse(source).to_html
      expect(html).to include('class="asciichem-polymer"')
      expect(html).to include("[CH<sub>2</sub>-CH<sub>2</sub>]<sub>1000</sub>")
    end

    it "renders HTML blocks joined by the middot connective" do
      html = parse("polymer[P](n=2){block[A](n=10){CH_2} . block[B](n=20){CH_3}}").to_html
      expect(html).to include("&middot;")
      expect(html).to include("<sub>10</sub>")
      expect(html).to include("<sub>20</sub>")
    end

    it "renders LaTeX bracket notation with a subscript" do
      tex = parse(source).to_latex
      expect(tex).to include("\\text{polymer}")
      expect(tex).to include("[PE]")
      expect(tex).to include("[CH2-CH2]_{1000}")
    end

    it "renders LaTeX blocks with the cdot connective" do
      tex = parse("polymer[P](n=2){block[A](n=10){CH_2} . block[B](n=20){CH_3}}").to_latex
      expect(tex).to include("\\cdot ")
      expect(tex).to include("_{10}")
      expect(tex).to include("_{20}")
    end

    it "renders linear SVG repeat-unit glyph text" do
      svg = parse(source).to_svg
      expect(svg).to include("<svg")
      expect(svg).to include("[CH_2-CH_2]_1000")
    end

    it "renders structural SVG via the linear fallback" do
      svg = parse(source).to_structural_svg
      expect(svg).to include("<svg")
      expect(svg).to include("[CH_2-CH_2]_1000")
    end

    it "renders JATS without raising" do
      expect { parse(source).to_jats }.not_to raise_error
    end

    it "produces deterministic output across runs" do
      src = "polymer[PS-b-PMMA](n=2){block[PS](n=100){CH_2-CH_2} . block[PMMA](n=200){CH_2-CH_3}}"
      %i[to_mathml to_html to_latex to_svg to_cml to_model_json].each do |format|
        expect(parse(src).public_send(format)).to eq(parse(src).public_send(format))
      end
    end
  end

  describe "CML round-trip" do
    [
      "polymer[PE](n=1000,head=H,tail=H){CH_2-CH_2}",
      "polymer[PVC](n=800){CH_2-CH(Cl)}",
      "polymer[PS-b-PMMA](n=2){block[PS](n=100){CH_2-CH(C_6H_5)} . block[PMMA](n=200){CH_2-C(CH_3)(CO_2CH_3)}}",
      "polymer[PE]{CH_2-CH_2}",
      "H_2O polymer[PE](n=10){CH_2-CH_2}"
    ].each do |source|
      it "round-trips #{source.inspect} via the aci: extension channel" do
        expect(AsciiChem::Cml.parse(parse(source).to_cml).to_text).to eq(source)
      end
    end

    it "rides the aci:polymer channel (chemicalml has no native polymer wire)" do
      xml = parse("polymer[PE](n=10){CH_2-CH_2}").to_cml
      expect(xml).to include("<aci:polymer")
      expect(xml).to include('xmlns:aci="https://asciichem.org/cml-ext"')
    end
  end

  describe "linter" do
    def errors(source)
      AsciiChem::Linter.run(parse(source)).select { |d| d.severity == :error }
    end

    it "passes a polymer with a positive integer n" do
      expect(errors("polymer[PE](n=1000){CH_2-CH_2}")).to be_empty
    end

    it "passes n=unknown" do
      expect(errors("polymer[PE](n=unknown){CH_2-CH_2}")).to be_empty
    end

    it "reports a missing n" do
      expect(errors("polymer[PE]{CH_2-CH_2}").map(&:message))
        .to include("polymer PE needs a degree of polymerization (n=positive integer or unknown)")
    end

    it "reports zero as an invalid degree of polymerization" do
      expect(errors("polymer[PE](n=0){CH_2-CH_2}").map(&:message))
        .to include(/polymer PE has invalid degree of polymerization "0"/)
    end

    it "reports a leading-zero degree of polymerization" do
      expect(errors("polymer[PE](n=007){CH_2-CH_2}").map(&:message))
        .to include(/invalid degree of polymerization "007"/)
    end

    it "reports a non-numeric degree of polymerization" do
      expect(errors("polymer[PE](n=many){CH_2-CH_2}").map(&:message))
        .to include(/invalid degree of polymerization "many"/)
    end

    it "reports an invalid block count" do
      src = "polymer[PE](n=2){block[PS](n=x){CH_2-CH_2}}"
      expect(errors(src).map(&:message))
        .to include('polymer PE has invalid block count "x" (positive integer or unknown)')
    end

    it "accepts a block count of unknown and a plain uncounted block" do
      expect(errors("polymer[PE](n=2){block[PS](n=unknown){CH_2-CH_2}}")).to be_empty
      expect(errors("polymer[PE](n=2){block[PS]{CH_2-CH_2}}")).to be_empty
    end

    it "names an unnamed polymer in the diagnostic" do
      expect(errors("polymer{CH_2-CH_2}").first.node.diagnostic_label).to eq("Polymer(unnamed)")
    end

    it "does not run element or valence checks inside repeat units" do
      # `Xx` inside a repeat unit is not walked: children are empty.
      expect(AsciiChem::Linter.run(parse("polymer[PE](n=10){Xx-Xx}"))).to be_empty
    end
  end

  describe "identity posture" do
    let(:stub_bin) { File.expand_path('../fixtures/inchi/stub-inchi-1', __dir__) }

    it "returns a sequence-level identity for a polymer" do
      node = polymer("polymer[PE](n=unknown){CH_2-CH_2}")
      identity = AsciiChem::Inchi.identity_for(node)
      expect(identity.sequence_sha256)
        .to eq(Digest::SHA256.hexdigest("polymer[PE](n=unknown){CH_2-CH_2}"))
      expect(identity.helm).to be_nil
      expect(identity.inchi).to be_nil
    end

    it "returns a sequence-level identity even when no engine is configured" do
      previous = AsciiChem::Inchi.engine
      AsciiChem::Inchi.engine = nil
      identity = AsciiChem::Inchi.identity_for(polymer("polymer[PE](n=10){CH_2-CH_2}"))
      expect(identity.sequence_sha256).to match(/\A[0-9a-f]{64}\z/)
    ensure
      AsciiChem::Inchi.engine = previous
    end

    it "expands a fixed-n single-block polymer to a discrete molecule with expand: true" do
      node = polymer("polymer[PE](n=2,head=H,tail=H){CH_2-CH_2}")
      engine = AsciiChem::Inchi::BinaryEngine.new(bin: stub_bin)
      identity = AsciiChem::Inchi.identity_for(node, engine: engine, expand: true)
      expect(identity.inchi).to eq("InChI=1S/C4H10/c1-3-4-2/h3-4H2,1-2H3")
      expect(identity.inchikey).to eq("IJDNQMDRQITEOD-UHFFFAOYSA-N")
      expect(identity.sequence_sha256).to match(/\A[0-9a-f]{64}\z/)
    end

    it "rejects expansion of an unknown or block polymer" do
      engine = AsciiChem::Inchi::BinaryEngine.new(bin: stub_bin)
      expect do
        AsciiChem::Inchi.identity_for(polymer("polymer[PE](n=unknown){CH_2-CH_2}"),
                                      engine: engine, expand: true)
      end.to raise_error(AsciiChem::Error, /cannot expand polymer: degree of polymerization/)

      block = polymer("polymer[PS-b-PMMA](n=2){block[PS](n=1){CH_2-CH_2} . block[PMMA](n=1){CH_2-CH_2}}")
      expect do
        AsciiChem::Inchi.identity_for(block, engine: engine, expand: true)
      end.to raise_error(AsciiChem::Error, /only a single plain repeat-unit block/)
    end
  end
end

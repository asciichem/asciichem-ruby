# frozen_string_literal: true

require "spec_helper"

RSpec.describe "Atom-mapped mechanism flows (#351)" do
  let(:clean_input) do
    "mechanism{\n  s1: C@map(1)-Br@map(2) + O@map(3) -> C@map(1)-O@map(3) + Br@map(2) | flow: :2 > :3\n}"
  end

  def step_of(text)
    AsciiChem.parse(text).nodes.first.steps.first
  end

  describe "parsing and canonical text" do
    it "binds :N endpoints to atom-map ids and round-trips" do
      formula = AsciiChem.parse(clean_input)
      flow = formula.nodes.first.steps.first.flows.first
      expect(flow.source).to eq(":2")
      expect(flow.target).to eq(":3")
      expect(flow.source_map).to eq("2")
      expect(flow.target_map).to eq("3")
      expect(formula.to_text).to eq(clean_input)
    end

    it "allows a plain endpoint beside a mapped endpoint" do
      text = "mechanism{\n  s1: C@map(1)-Br@map(2) -> C@map(1) + Br@map(2) | flow: C-Br > :1\n}"
      flow = step_of(text).flows.first
      expect(flow.source).to eq("C-Br")
      expect(flow.source_map).to be_nil
      expect(flow.target).to eq(":1")
      expect(flow.target_map).to eq("1")
      expect(AsciiChem.parse(text).to_text).to eq(text)
    end

    it "keeps plain-text flows unchanged" do
      text = "mechanism{\n  s1: A-B -> A + B | flow: A-B > A; B > B-C\n}"
      flows = step_of(text).flows
      expect(flows.map { |f| [f.source, f.target] }).to eq([%w[A-B A], %w[B B-C]])
      expect(flows.map(&:source_map)).to eq([nil, nil])
      expect(AsciiChem.parse(text).to_text).to eq(text)
    end
  end

  describe "wire form" do
    it "emits sourceAtomMap and targetAtomMap and restores them" do
      formula = AsciiChem.parse(clean_input)
      json = JSON.parse(formula.to_model_json)
      flow = json["nodes"].first["steps"].first["flows"].first
      expect(flow).to eq("source" => ":2", "target" => ":3",
                         "sourceAtomMap" => "2", "targetAtomMap" => "3")
      restored = AsciiChem.from_model_json(formula.to_model_json)
      expect(restored.to_text).to eq(clean_input)
    end

    it "omits the atom-map keys for plain flows" do
      text = "mechanism{\n  s1: A-B -> A + B | flow: A-B > A\n}"
      flow = JSON.parse(AsciiChem.parse(text).to_model_json)["nodes"].first["steps"].first["flows"].first
      expect(flow).to eq("source" => "A-B", "target" => "A")
    end
  end

  describe "CML round-trip" do
    it "round-trips a mapped mechanism through the mechanism text carrier" do
      formula = AsciiChem.parse(clean_input)
      expect(AsciiChem::Cml.parse(formula.to_cml).to_text).to eq(clean_input)
    end
  end

  describe "reaction-centre validation" do
    def messages(text)
      AsciiChem::Linter.run(AsciiChem.parse(text)).map { |d| [d.severity, d.message] }
    end

    it "leaves a clean mapped mechanism clean" do
      expect(AsciiChem::Linter.run(AsciiChem.parse(clean_input))).to eq([])
    end

    it "flags a source atom that keeps its bonds" do
      text = clean_input.sub("flow: :2 > :3", "flow: :1 > :3")
      diagnostics = messages(text)
      expect(diagnostics.length).to eq(1)
      expect(diagnostics.first.first).to eq(:error)
      expect(diagnostics.first.last).to include("flow-source-not-broken")
      expect(diagnostics.first.last).to include("bond order 1 -> 1")
    end

    it "flags a target atom that gains no bond" do
      text = clean_input.sub("flow: :2 > :3", "flow: :2 > :1")
      diagnostics = messages(text)
      expect(diagnostics.length).to eq(1)
      expect(diagnostics.first.first).to eq(:error)
      expect(diagnostics.first.last).to include("flow-target-not-formed")
    end

    it "flags a source map absent from the reactants" do
      text = clean_input.sub("flow: :2 > :3", "flow: :9 > :3")
      diagnostics = messages(text)
      expect(diagnostics.length).to eq(1)
      expect(diagnostics.first.first).to eq(:error)
      expect(diagnostics.first.last).to include("unmapped-flow")
      expect(diagnostics.first.last).to include("source :9")
    end

    it "flags a target map absent from the products" do
      text = clean_input.sub("flow: :2 > :3", "flow: :2 > :9")
      diagnostics = messages(text)
      expect(diagnostics.length).to eq(1)
      expect(diagnostics.first.first).to eq(:error)
      expect(diagnostics.first.last).to include("unmapped-flow")
      expect(diagnostics.first.last).to include("target :9")
    end

    it "warns on a plain-text flow without atom maps" do
      text = "mechanism{\n  s1: C-Br -> C + Br | flow: C-Br > C\n}"
      diagnostics = messages(text)
      expect(diagnostics.length).to eq(1)
      expect(diagnostics.first.first).to eq(:warning)
      expect(diagnostics.first.last).to include("unmapped-flow")
    end

    it "warns for the plain endpoint and errors for the mapped endpoint's failure together" do
      text = clean_input.sub("flow: :2 > :3", "flow: C-Br > :1")
      diagnostics = messages(text)
      expect(diagnostics.map(&:first)).to contain_exactly(:error, :warning)
      expect(diagnostics.map(&:last).join("\n")).to include("flow-target-not-formed")
      expect(diagnostics.map(&:last).join("\n")).to include("unmapped-flow")
    end

    it "compares bond-order sums across double bonds" do
      text = "mechanism{\n  s1: C@map(1)=O@map(2) -> C@map(1)-O@map(2) | flow: :1 > :2\n}"
      diagnostics = messages(text)
      expect(diagnostics.length).to eq(1)
      expect(diagnostics.first.last).to include("flow-target-not-formed")
      expect(diagnostics.first.last).to include("bond order 2 -> 1")
    end
  end
end

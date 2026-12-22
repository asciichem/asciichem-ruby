# frozen_string_literal: true

require "spec_helper"

# Ractor (actor-model) support: a worker Ractor parses and renders on
# its own — no shared mutable state crosses the boundary. The main
# Ractor warms the autoload tree and publishes the shareable state
# (the registered PARG grammar handle, the deep-frozen tables and
# registries); a worker parses through the native handle and renders
# through the shareable constant tables, keeping its own per-Ractor
# caches (RactorState).
#
# Excluded until the upstream Ractors land: to_cml (chemicalml
# context registration) and to_structural_svg (elkrb algorithm
# registry).
RSpec.describe "Ractor support", if: defined?(Ractor) do
  # Resolve the autoload tree in the MAIN Ractor first: a child
  # Ractor's autoload request is serviced by main on Ruby 3.4+, and
  # Ruby 3.3 forbids autoload inside a non-main Ractor outright
  # ("require by autoload on non-main Ractor is not supported").
  before(:all) do
    warm = AsciiChem.parse("H_2O")
    %i[to_text to_mathml to_html to_latex to_svg].each { |format| warm.public_send(format) }
    AsciiChem.from_model_json(warm.to_model_json)
    AsciiChem.parse("`x^2`").to_mathml
    AsciiChem::Linter.run(warm)
    smiles = AsciiChem.parse_smiles("CCO")
    smiles.to_smiles
    AsciiChem.parse_molfile(smiles.to_molfile)
    AsciiChem::Layout
    AsciiChem::RactorState.main?
  end

  # Ruby 4.0 removed Ractor#take in favour of #value.
  def ractor_result(ractor)
    ractor.respond_to?(:value) ? ractor.value : ractor.take
  end

  it "parses and renders in a non-main Ractor" do
    r = Ractor.new { AsciiChem.parse("H_2O").to_text }
    expect(ractor_result(r)).to eq("H_2O")
  end

  it "renders the text-based formats identically to the main Ractor" do
    input = "2H_2 + O_2 <=>[Fe][400C] 2H_2O"
    main = AsciiChem.parse(input)
    rendered = Ractor.new(input) do |text|
      model = AsciiChem.parse(text)
      [model.to_text, model.to_mathml, model.to_html, model.to_latex, model.to_svg]
    end
    text, mathml, html, latex, svg = ractor_result(rendered)

    expect(text).to eq(main.to_text)
    expect(mathml).to eq(main.to_mathml)
    expect(html).to eq(main.to_html)
    expect(latex).to eq(main.to_latex)
    expect(svg).to eq(main.to_svg)
  end

  it "parses and renders correctly across parallel Ractors" do
    inputs = ["H_2O", "SO_4^2-", "Ca(OH)_2", "N_2 + 3H_2 <=>[Fe][400C] 2NH_3"]
    ractors = inputs.map do |text|
      Ractor.new(text) { |input| AsciiChem.parse(input).to_mathml }
    end
    expect(ractors.map { |r| ractor_result(r) }).to eq(inputs.map { |i| AsciiChem.parse(i).to_mathml })
  end

  it "raises the same ParseError in a Ractor" do
    expected = begin
      AsciiChem.parse("H_2O(")
    rescue AsciiChem::ParseError => e
      e.message
    end
    message = Ractor.new do
      begin
        AsciiChem.parse("H_2O(")
        nil
      rescue AsciiChem::ParseError => err
        err.message
      end
    end
    expect(ractor_result(message)).to eq(expected)
  end

  it "parses SMILES and writes SMILES in a Ractor" do
    text = Ractor.new { AsciiChem.parse_smiles("c1ccccc1").to_smiles }
    expect(ractor_result(text)).to eq(AsciiChem.parse_smiles("c1ccccc1").to_smiles)
  end

  it "parses and writes a molfile in a Ractor" do
    mol = AsciiChem.parse_smiles("CCO").to_molfile
    written = Ractor.new(mol) { |text| AsciiChem.parse_molfile(text).to_molfile }
    expect(ractor_result(written)).to eq(mol)
  end

  it "runs the linter in a Ractor" do
    messages = Ractor.new do
      AsciiChem::Linter.run(AsciiChem.parse("H_2O")).map(&:message)
    end
    expect(ractor_result(messages)).to eq(AsciiChem::Linter.run(AsciiChem.parse("H_2O")).map(&:message))
  end

  it "renders embedded math in a Ractor" do
    expected_text = AsciiChem.parse("`x^2`").to_text
    expected_mathml = AsciiChem.parse("`x^2`").to_mathml
    rendered = Ractor.new do
      model = AsciiChem.parse("`x^2`")
      [model.to_text, model.to_mathml]
    end
    text, mathml = ractor_result(rendered)
    expect(text).to eq(expected_text)
    expect(mathml).to eq(expected_mathml)
  end

  it "carries the wire form through a Ractor" do
    json = AsciiChem.parse("H_2O").to_model_json
    round_trip = Ractor.new(json) { |text| AsciiChem.from_model_json(text).to_model_json }
    expect(ractor_result(round_trip)).to eq(json)
  end

  it "keeps per-Ractor caches independent" do
    r = Ractor.new { AsciiChem::RactorState.main? }
    expect(ractor_result(r)).to be(false)
  end

  it "uses a custom Layout backend in the main Ractor only" do
    # The default built-in backend is stateless; a non-main Ractor
    # builds its own instead of reading the main Ractor's memo.
    r = Ractor.new { AsciiChem::Layout.backend.class.name }
    expect(ractor_result(r)).to eq("AsciiChem::Layout::BuiltinBackend")
  end
end

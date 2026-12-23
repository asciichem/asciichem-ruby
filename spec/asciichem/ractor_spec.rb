# frozen_string_literal: true

require "spec_helper"

# Ractor (actor-model) support: a worker Ractor parses and renders on
# its own. The boundary is an architecture, not a helper — global
# read-only content is shared (AsciiChem::Global: the deep-frozen
# tables and registries, plus the explicitly published grammar handle
# and FFI bindings); context is not (AsciiChem::Context: the per-Ractor
# grammar/transform instances, layout backend, resolver cache). The
# main Ractor warms the autoload tree and publishes; a worker reads
# the published content and builds its own context.
#
# Still main-Ractor-only, upstream class-level state: to_cml
# (chemicalml context registration) and to_structural_svg (elkrb
# algorithm registry). The wire form (to_model_json /
# from_model_json) runs in a worker. Embedded math is pending: it
# passed on plurimath 0.12.24 and 0.12.25 regressed the worker-side
# require (plurimath#758).
RSpec.describe "Ractor support", if: defined?(Ractor) do
  # Resolve the autoload tree in the MAIN Ractor first: a child
  # Ractor's autoload request is serviced by main on Ruby 3.4+, and
  # Ruby 3.3 forbids autoload inside a non-main Ractor outright
  # ("require by autoload on non-main Ractor is not supported").
  before(:all) do
    warm = AsciiChem.parse("H_2O")
    %i[to_text to_mathml to_html to_latex to_svg].each { |format| warm.public_send(format) }
    AsciiChem::Linter.run(warm)
    smiles = AsciiChem.parse_smiles("CCO")
    smiles.to_smiles
    AsciiChem.parse_molfile(smiles.to_molfile)
    AsciiChem::Layout
    AsciiChem.from_model_json(warm.to_model_json)
    AsciiChem.parse("`x^2`").to_mathml
    # Ruby 3.3 forbids autoload in a non-main Ractor; lutaml 0.12.39
    # autoloads its serialization and XML-decision stack lazily
    # (RuleValueExtractor, TypeError, CompiledRule, Xml::Decisions,
    # Xml::Transformation, Xml::TransformationSupport, ... — the
    # autoload tables of lutaml/model.rb and lutaml/xml/format.rb), so
    # resolve every Lutaml::Model top-level and Lutaml::Xml (nested)
    # autoload on the main Ractor first. lutaml 0.12.39 also registers
    # one dangling autoload (Register::ModelTreeImporter), hence the
    # rescue.
    lutaml_warm = lambda do |mod, depth|
      mod.constants(false).each do |name|
        const = begin
          mod.const_get(name)
        rescue NameError, LoadError
          next
        end
        lutaml_warm.call(const, depth - 1) if depth.positive? && const.is_a?(Module)
      end
    end
    lutaml_warm.call(Lutaml::Model, 0)
    lutaml_warm.call(Lutaml::Xml, 2)
    AsciiChem::Context.main?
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

  it "carries the wire form through a Ractor" do
    json = AsciiChem.parse("H_2O").to_model_json
    round_trip = Ractor.new(json) { |text| AsciiChem.from_model_json(text).to_model_json }
    expect(ractor_result(round_trip)).to eq(json)
  end

  # plurimath 0.12.25's require_dependency raises NoMethodError in every
  # worker Ractor (plurimath#758); every other release carries the
  # worker-side parse, so the example runs there.
  embedded_math_in_worker = Gem.loaded_specs.fetch("plurimath").version != Gem::Version.new("0.12.25")

  it "renders embedded math in a Ractor", if: embedded_math_in_worker do
    expected_mathml = AsciiChem.parse("`x^2`").to_mathml
    rendered = Ractor.new { AsciiChem.parse("`x^2`").to_mathml }
    expect(ractor_result(rendered)).to eq(expected_mathml)
  end

  it "keeps per-Ractor caches independent" do
    r = Ractor.new { AsciiChem::Context.main? }
    expect(ractor_result(r)).to be(false)
  end

  it "keeps a configured Layout backend in the Ractor that set it" do
    # Context: the configuration belongs to the Ractor that set it; a
    # worker builds the stateless built-in instead of reading it.
    custom = Class.new { def layout(*) = nil }.new
    AsciiChem::Layout.backend = custom
    expect(AsciiChem::Layout.backend).to be(custom)
    r = Ractor.new { AsciiChem::Layout.backend.class.name }
    expect(ractor_result(r)).to eq("AsciiChem::Layout::BuiltinBackend")
  ensure
    AsciiChem::Layout.backend = AsciiChem::Layout::BuiltinBackend.new
  end

  it "reads published global content in a worker and refuses a worker publish" do
    handle = AsciiChem::Global[:parg_handle]
    expect(handle).to be_a(Integer)
    r = Ractor.new do
      write = begin
        AsciiChem::Global.publish(:spec_worker_write, 1)
        "published"
      rescue AsciiChem::Error => e
        e.message
      end
      [AsciiChem::Global[:parg_handle], write]
    end
    read, write = ractor_result(r)
    expect(read).to eq(handle)
    expect(write).to match(/main Ractor/)
  end
end

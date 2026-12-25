# frozen_string_literal: true

require "spec_helper"
require "tmpdir"

# Ractor (actor-model) support: a worker Ractor parses and renders on
# its own. The boundary is an architecture, not a helper — global
# read-only content is shared (AsciiChem::Global: the deep-frozen
# tables and registries, plus the explicitly published grammar handle
# and FFI bindings); context is not (AsciiChem::Context: the per-Ractor
# grammar/transform instances, layout backend, resolver cache). The
# main Ractor warms through AsciiChem.warm_for_ractors! — it publishes
# the first-use global content and resolves every lazily loaded
# constant (Ruby 3.3 forbids autoload in a non-main Ractor); a worker
# reads the published content and builds its own context.
#
# The elkrb-backed surfaces (structural SVG, the laid molfile writer,
# the InChI identity pipe) run in a worker on elkrb 2.0.3+, whose
# layout registry is shareable (claricle/elkrb#119, fixed); their
# examples below are gated on a capability probe because the gemspec's
# range still admits older elkrb. Live network resolution in a worker
# needs Ruby 3.4+ (Timeout::State::GLOBAL_STATE is non-shareable on
# 3.3 — #293); the offline transport is covered.
RSpec.describe "Ractor support", if: defined?(Ractor) do
  before(:all) { AsciiChem.warm_for_ractors! }

  # Ruby 4.0 removed Ractor#take in favour of #value.
  def ractor_result(ractor)
    ractor.respond_to?(:value) ? ractor.value : ractor.take
  end

  # The recorded PubChem exchange (spec/fixtures/resolver): the worker
  # builds its own transport and cache from the fixture path, so no
  # network is touched and nothing unshareable crosses the boundary.
  resolver_fixture = File.expand_path("../fixtures/resolver/pubchem/aspirin.json", __dir__).freeze

  # The chemomer engine: the precompiled gem's bundled cdylib, or
  # CHEMOMER_LIB. nil without one (the engine examples skip).
  let(:native_engine_lib) do
    AsciiChem::ChemomerLib.resolve
  rescue AsciiChem::Error
    nil
  end

  # elkrb before 2.0.3 keeps a class-level layout registry that is not
  # shareable (claricle/elkrb#119): probe the capability in a worker
  # rather than pinning a version, so the layout examples run wherever
  # the registry is shareable.
  # The probe answers inside the worker — a Ractor that dies on the
  # IsolationError is reported as an uncaught thread exception (and
  # aborts the process on Ruby 3.4).
  let(:elkrb_in_worker) do
    probe = Ractor.new do
      begin
        !Elkrb::Layout::AlgorithmRegistry.get("layered").nil?
      rescue Ractor::IsolationError
        false
      end
    end
    ractor_result(probe)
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

  it "parses and writes a molfile with authored coordinates in a Ractor" do
    # Authored x2/y2 coordinates ride verbatim — no layout is computed,
    # so this path does not need elkrb (the laid writer is gated below).
    mol = AsciiChem.parse_smiles("CCO").to_molfile
    written = Ractor.new(mol) { |text| AsciiChem.parse_molfile(text).to_molfile }
    expect(ractor_result(written)).to eq(mol)
  end

  it "carries CML through a Ractor" do
    cml = AsciiChem.parse("H_2O").to_cml
    round_trip = Ractor.new(cml) { |xml| AsciiChem::Cml.parse(xml).to_text }
    expect(ractor_result(round_trip)).to eq("H_2O")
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

  it "resolves a substance through the resolver in a Ractor (recorded transport)" do
    resolved = Ractor.new(resolver_fixture) do |path|
      body = File.read(path).freeze
      fetch = Struct.new(:body) do
        def get(_url, _headers = {}) = body
      end.new(body)
      cache = AsciiChem::Resolver::Cache.new(dir: Dir.mktmpdir)
      AsciiChem::Resolver.resolve(value: "aspirin", convention: "name",
                                  fetch: fetch, cache: cache).preferred_name
    end
    expect(ractor_result(resolved)).to eq("2-acetyloxybenzoic acid")
  end

  it "builds citation bibitems in a Ractor (recorded transport)" do
    sources = Ractor.new(resolver_fixture) do |path|
      body = File.read(path).freeze
      fetch = Struct.new(:body) do
        def get(_url, _headers = {}) = body
      end.new(body)
      cache = AsciiChem::Resolver::Cache.new(dir: Dir.mktmpdir)
      molecule = AsciiChem.parse('CC(=O)OC1=CC=CC=C1C(=O)O @name("aspirin") @cite("pubchem")').nodes.first
      AsciiChem::Citation.for_molecule(molecule, cache: cache, fetch: fetch, sources: [:pubchem]).map(&:first)
    end
    expect(ractor_result(sources)).to eq(["pubchem"])
  end

  it "derives the RInChI lines from an RXNfile in a Ractor through the published binding" do
    skip "needs the chemomer engine (CHEMOMER_LIB or the precompiled gem)" unless native_engine_lib

    rxn = <<~RXN
      $RXN
      water-is-water
        chemomer recording

        1  1
      $MOL

        AsciiChem

        1  0  0  0  0  0  0  0  0  0999 V2000
         12.0000   12.0000    0.0000 O   0  0  0  0  0  0  0  0  0  0  0  0  0
      M  END
      $MOL

        AsciiChem

        1  0  0  0  0  0  0  0  0  0999 V2000
         12.0000   12.0000    0.0000 O   0  0  0  0  0  0  0  0  0  0  0  0  0
      M  END
    RXN
    rinchi = Ractor.new(rxn) do |text|
      AsciiChem::Rinchi.derive_from_rxnfile(text, engine: AsciiChem::Rinchi::NativeEngine.new).rinchi
    end
    expect(ractor_result(rinchi)).to eq("RInChI=1.00.1S/H2O/h1H2<>H2O/h1H2/d+")
  end

  it "renders the structural SVG in a Ractor" do
    skip "needs elkrb 2.0.3+ (shareable layout registry, claricle/elkrb#119)" unless elkrb_in_worker

    svg = Ractor.new { AsciiChem.parse_smiles("CCO").to_structural_svg }
    expect(ractor_result(svg)).to eq(AsciiChem.parse_smiles("CCO").to_structural_svg)
  end

  it "lays out a molfile in a Ractor" do
    skip "needs elkrb 2.0.3+ (shareable layout registry, claricle/elkrb#119)" unless elkrb_in_worker

    laid = Ractor.new { AsciiChem::Molfile.write(AsciiChem.parse_smiles("CCO").nodes.first) }
    expect(ractor_result(laid)).to eq(AsciiChem::Molfile.write(AsciiChem.parse_smiles("CCO").nodes.first))
  end

  it "derives the InChI identity in a Ractor through the published binding" do
    skip "needs the chemomer engine (CHEMOMER_LIB or the precompiled gem)" unless native_engine_lib
    skip "needs elkrb 2.0.3+ (shareable layout registry, claricle/elkrb#119)" unless elkrb_in_worker

    inchi = Ractor.new("CCO") do |smiles|
      AsciiChem::Inchi::NativeEngine.new.identity(AsciiChem.parse_smiles(smiles).nodes.first).inchi
    end
    expect(ractor_result(inchi)).to eq("InChI=1S/C2H6O/c1-2-3/h3H,2H2,1H3")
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

  # net/http opens its connection under Timeout; the stdlib Timeout
  # state became shareable in Ruby 3.4 (#293).
  network_in_worker = Gem::Version.new(RUBY_VERSION) >= Gem::Version.new("3.4")

  it "explains a live lookup from a worker on Ruby 3.3 instead of raising the Timeout isolation error",
     unless: network_in_worker do
    explained = Ractor.new do
      begin
        AsciiChem::Resolver::NetFetch.new.get("https://pubchem.ncbi.nlm.nih.gov/")
        "fetched"
      rescue AsciiChem::Error => e
        e.message
      end
    end
    expect(ractor_result(explained)).to match(/needs the main Ractor on this Ruby/)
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

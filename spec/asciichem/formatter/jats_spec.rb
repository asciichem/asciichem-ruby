# frozen_string_literal: true

require "spec_helper"
require "base64"
require "rexml/document"
require "stringio"
require "asciichem/cli"

RSpec.describe AsciiChem::Formatter::Jats do
  def render(source)
    AsciiChem.parse(source).to_jats
  end

  def parse_xml(xml)
    REXML::Document.new(xml)
  end

  it "wraps a formula in alternatives with MathML and an inline-graphic" do
    xml = render("H_2O")
    expect(xml).not_to include("<?xml")
    expect(xml).to start_with('<alternatives xmlns:xlink="http://www.w3.org/1999/xlink">')
    expect(xml).to include("<math xmlns=\"http://www.w3.org/1998/Math/MathML\">")
    expect(xml).to include('<inline-graphic xlink:href="data:image/svg+xml;base64,')
    expect(xml).to end_with("</alternatives>")
    expect { parse_xml(xml) }.not_to raise_error
  end

  it "embeds the SVG rendering in the inline-graphic data URI" do
    formula = AsciiChem.parse("H-O-H")
    xml = formula.to_jats
    encoded = xml[%r{data:image/svg\+xml;base64,([A-Za-z0-9+/=]+)}, 1]
    expect(Base64.strict_decode64(encoded)).to eq(formula.to_svg)
  end

  it "embeds the exact MathML rendering" do
    formula = AsciiChem.parse("H_2O")
    xml = formula.to_jats
    math = xml[%r{<math.*</math>}m]
    expected = formula.to_mathml.sub(/\A<\?xml[^>]*\?>\s*/, "").strip
    expect(math).to eq(expected)
  end

  it "renders embedded math without an inline-graphic" do
    xml = render("`K_c = 1`")
    expect(xml).to start_with("<alternatives>")
    expect(xml).to include("<math")
    expect(xml).not_to include("inline-graphic")
    expect(xml).not_to include("xmlns:xlink")
    expect { parse_xml(xml) }.not_to raise_error
  end

  it "renders mixed embedded math and structure with a numbered inline-graphic" do
    xml = render("`K_c = 1` H_2O")
    expect(xml).to include("<math")
    expect(xml).to include("<inline-graphic")
    expect { parse_xml(xml) }.not_to raise_error
  end

  it "wraps reactions in disp-formula" do
    xml = render("H_2 + O_2 -> H_2O")
    expect(xml).to start_with("<disp-formula>")
    expect(xml).to include('<alternatives xmlns:xlink="http://www.w3.org/1999/xlink">')
    expect(xml).to include('<inline-graphic xlink:href="data:image/svg+xml;base64,')
    expect(xml).to end_with("</alternatives></disp-formula>")
    expect { parse_xml(xml) }.not_to raise_error
  end

  it "wraps reaction cascades in disp-formula" do
    xml = render("A -> B -> C")
    expect(xml).to start_with("<disp-formula>")
    expect { parse_xml(xml) }.not_to raise_error
  end

  it "renders text nodes as escaped text inside alternatives" do
    xml = render('"hello <world> & friends"')
    expect(xml).to eq("<alternatives>hello &lt;world&gt; &amp; friends</alternatives>")
    expect(parse_xml(xml).root.text).to eq("hello <world> & friends")
  end

  it "is deterministic" do
    expect(render("H_2O")).to eq(render("H_2O"))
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

    it "emits JATS with convert -t jats" do
      out = run("convert", "-i", "H_2O", "-t", "jats")
      expect(out).to include("<alternatives")
      expect(out).to include("<inline-graphic")
    end
  end
end

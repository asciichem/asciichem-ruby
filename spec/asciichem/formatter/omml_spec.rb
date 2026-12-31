# frozen_string_literal: true

require "spec_helper"
require "stringio"
require "asciichem/cli"

RSpec.describe AsciiChem::Formatter::Omml do
  def render(source)
    AsciiChem.parse(source).to_omml
  end

  it "renders embedded math through Plurimath's OMML model" do
    omml = render("`K_c = 1`")
    expect(omml).to start_with("<m:oMathPara ")
    expect(omml).to include("<m:oMath>")
    expect(omml).to include("<m:sSub>")
    expect(omml).to include("<m:t>K</m:t>")
    expect(omml).to include("<m:t>c</m:t>")
    expect(omml).to include("<m:t>=</m:t>")
    expect(omml).to include("<m:t>1</m:t>")
    expect(omml).to include("</m:oMath>\n</m:oMathPara>")
  end

  it "renders each embedded-math node as its own OMML document" do
    omml = render("`a = b` `c = d`")
    expect(omml.scan("<m:oMathPara ").length).to eq(2)
    expect(omml.scan("</m:oMathPara>").length).to eq(2)
  end

  it "rejects non-math nodes with a FormatError" do
    expect { AsciiChem.parse("H_2O").to_omml }
      .to raise_error(AsciiChem::FormatError, /omml output needs embedded math/)
    expect { AsciiChem.parse("H_2O `K_c = 1`").to_omml }
      .to raise_error(AsciiChem::FormatError, /omml output needs embedded math/)
  end

  it "rejects invalid AsciiMath as a ParseError" do
    expect { AsciiChem.parse("`K_c = P]/[R]`").to_omml }
      .to raise_error(AsciiChem::ParseError, /not valid AsciiMath/)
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

    it "emits OMML with convert -t omml" do
      out = run("convert", "-i", "`K_c = 1`", "-t", "omml")
      expect(out).to start_with("<m:oMathPara ")
      expect(out).to include("<m:oMath>")
    end

    it "exits 2 with a FormatError for non-math input" do
      expect { AsciiChem::Cli.start(["convert", "-i", "H_2O", "-t", "omml"]) }
        .to raise_error(SystemExit) { |error| expect(error.status).to eq(2) }
    end
  end
end

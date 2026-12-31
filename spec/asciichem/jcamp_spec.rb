# frozen_string_literal: true

require "spec_helper"
require "stringio"
require "asciichem/cli"

RSpec.describe AsciiChem::Jcamp do
  let(:ir) do
    <<~JDX
      ##TITLE=Ethanol IR
      ##JCAMP-DX=4.24
      ##DATA TYPE=INFRARED SPECTRUM
      ##XUNITS=1/CM
      ##YUNITS=TRANSMITTANCE
      ##FIRSTX=400
      ##LASTX=4000
      ##NPOINTS=3
      ##PEAK TABLE=(XY..XY)
      400, 10 $$ trailing comment
      1000, 55.5
      4000, 100
      ##END=
    JDX
  end

  describe ".parse" do
    it "imports an IR PEAK TABLE to spectrum text" do
      expect(described_class.parse(ir).to_text).to eq(
        "spectrum[ir](title=Ethanol IR,xunits=1/CM,yunits=TRANSMITTANCE){\n  " \
        "400: 10\n  1000: 55.5\n  4000: 100\n}"
      )
    end

    it "applies XFACTOR and YFACTOR and skips ignored records" do
      jdx = <<~'JDX'
        ##TITLE=Ethanol 1H NMR
        ##JCAMP-DX=4.24
        $$ vendor comment
        ##DATA TYPE=NMR SPECTRUM
        ##ORIGIN=Test Lab
        ##OWNER=Public Domain
        ##CAS REGISTRY NO=64-17-5
        ##XUNITS=PPM
        ##YUNITS=ARBITRARY UNITS
        ##XFACTOR=1
        ##YFACTOR=2
        ##$CUSTOM=ignored
        ##XYPOINTS=(XY..XY)
        1.2, 1.5
        7.2, 2.5
        ##END=
      JDX
      formula = described_class.parse(jdx)
      expect(formula.to_text).to eq(
        "spectrum[nmr](title=Ethanol 1H NMR,xunits=PPM," \
        "yunits=ARBITRARY UNITS){\n  1.2: 3\n  7.2: 5\n}"
      )
    end

    it "imports AFFN XYDATA (X++(Y..Y)) with the FIRSTX/LASTX step" do
      jdx = <<~JDX
        ##TITLE=Methane MS
        ##JCAMP-DX=4.24
        ##DATA TYPE=MASS SPECTRUM
        ##XUNITS=M/Z
        ##YUNITS=RELATIVE INTENSITY
        ##FIRSTX=15
        ##LASTX=19
        ##NPOINTS=5
        ##XFACTOR=1
        ##YFACTOR=1
        ##XYDATA=(X++(Y..Y))
        15 10 20 30 40
        19 50
        ##END=
      JDX
      expect(described_class.parse(jdx).to_text).to eq(
        "spectrum[ms](title=Methane MS,xunits=M/Z," \
        "yunits=RELATIVE INTENSITY){\n  15: 10\n  16: 20\n  17: 30\n  " \
        "18: 40\n  19: 50\n}"
      )
    end

    it "imports XYDATA in the inline-pairs form" do
      jdx = <<~JDX
        ##DATA TYPE=RAMAN SPECTRUM
        ##XYDATA=(XY..XY)
        100, 1 200, 2
        ##END=
      JDX
      expect(described_class.parse(jdx).to_text).to eq(
        "spectrum[raman]{\n  100: 1\n  200: 2\n}"
      )
    end

    it "rejects a malformed record" do
      expect { described_class.parse("##DATA TYPE=INFRARED SPECTRUM\n##TITLE\n##END=\n") }
        .to raise_error(AsciiChem::ParseError, /malformed JCAMP-DX record at line 2/)
    end

    it "rejects an unsupported record" do
      expect { described_class.parse("##DATA TYPE=INFRARED SPECTRUM\n##FOO=bar\n##END=\n") }
        .to raise_error(AsciiChem::ParseError, /unsupported JCAMP-DX record ##FOO \(line 2\)/)
    end

    it "rejects an unsupported DATA TYPE" do
      expect { described_class.parse("##DATA TYPE=X-RAY SPECTRUM\n##END=\n") }
        .to raise_error(AsciiChem::ParseError,
                        /unsupported JCAMP-DX DATA TYPE "X-RAY SPECTRUM" \(line 1\)/)
    end

    it "rejects an unsupported data form" do
      jdx = <<~JDX
        ##DATA TYPE=INFRARED SPECTRUM
        ##XYDATA=(X++(Y..Y), DIF)
        15 10
        ##END=
      JDX
      expect { described_class.parse(jdx) }
        .to raise_error(AsciiChem::ParseError,
                        /unsupported JCAMP-DX data form "\(X\+\+\(Y\.\.Y\), DIF\)" \(line 2\)/)
    end

    it "rejects an invalid number with its line" do
      jdx = <<~JDX
        ##DATA TYPE=INFRARED SPECTRUM
        ##PEAK TABLE=(XY..XY)
        400, abc
        ##END=
      JDX
      expect { described_class.parse(jdx) }
        .to raise_error(AsciiChem::ParseError,
                        /invalid number "abc" \(line 3\)/)
    end

    it "rejects pair data with an odd value count" do
      jdx = <<~JDX
        ##DATA TYPE=INFRARED SPECTRUM
        ##PEAK TABLE=(XY..XY)
        400, 10, 500
        ##END=
      JDX
      expect { described_class.parse(jdx) }
        .to raise_error(AsciiChem::ParseError, /even number of values \(line 3\)/)
    end

    it "rejects X++ data without NPOINTS" do
      jdx = <<~JDX
        ##DATA TYPE=INFRARED SPECTRUM
        ##XYDATA=(X++(Y..Y))
        15 10
        ##END=
      JDX
      expect { described_class.parse(jdx) }
        .to raise_error(AsciiChem::ParseError, /needs ##NPOINTS=/)
    end

    it "rejects X++ data whose point count differs from NPOINTS" do
      jdx = <<~JDX
        ##DATA TYPE=MASS SPECTRUM
        ##FIRSTX=15
        ##LASTX=16
        ##NPOINTS=3
        ##XYDATA=(X++(Y..Y))
        15 10 20
        ##END=
      JDX
      expect { described_class.parse(jdx) }
        .to raise_error(AsciiChem::ParseError,
                        /##NPOINTS=3 but data holds 2 points/)
    end

    it "rejects missing DATA TYPE" do
      expect { described_class.parse("##END=\n") }
        .to raise_error(AsciiChem::ParseError, /missing ##DATA TYPE=/)
    end

    it "rejects missing data records" do
      expect { described_class.parse("##DATA TYPE=INFRARED SPECTRUM\n##END=\n") }
        .to raise_error(AsciiChem::ParseError, /has no data record/)
    end

    it "rejects a truncated file without END" do
      expect { described_class.parse("##DATA TYPE=INFRARED SPECTRUM\n") }
        .to raise_error(AsciiChem::ParseError, /missing ##END= record \(truncated file\)/)
    end

    it "rejects duplicate data records" do
      jdx = <<~JDX
        ##DATA TYPE=INFRARED SPECTRUM
        ##PEAK TABLE=(XY..XY)
        400, 10
        ##XYDATA=(XY..XY)
        500, 20
        ##END=
      JDX
      expect { described_class.parse(jdx) }
        .to raise_error(AsciiChem::ParseError, /duplicate JCAMP-DX data record/)
    end
  end

  describe "spectrum stick-plot SVG" do
    let(:plot) do
      AsciiChem.parse("spectrum[ir](title=Water,xunits=1/CM){\n  400: 10\n  1000: 55.5\n  4000: 100\n}")
               .to_svg
    end

    it "draws a deterministic 480x320 plot with title, desc and axes" do
      expect(plot).to start_with("<?xml")
      expect(plot).to include('width="480" height="320" viewBox="0 0 480 320"')
      expect(plot).to include('role="img" aria-label="spectrum[ir] — Water stick plot"')
      expect(plot).to include("<title>spectrum[ir] — Water stick plot</title>")
      expect(plot).to include(
        "<desc>spectrum[ir] — Water stick plot with 3 peaks; " \
        "x: position (1/CM), y: intensity</desc>"
      )
      expect(plot).to include(">position (1/CM)</text>")
      expect(plot).to include(">intensity</text>")
      # x ticks 400, 1300, 2200, 3100, 4000
      %w[400 1300 2200 3100 4000].each do |tick|
        expect(plot).to include(">#{tick}</text>")
      end
      # y ticks 0, 33.333333, 66.666667, 100
      expect(plot).to include(">33.333333</text>")
      expect(plot).to include(">66.666667</text>")
    end

    it "draws one stick per peak proportional to intensity" do
      sticks = plot.lines.grep(/stroke-width="1.5"/)
      expect(sticks.length).to eq(3)
      expect(sticks[0]).to include('<line x1="56" y1="276" x2="56" y2="252"')
      expect(sticks[1]).to include('<line x1="123.3" y1="276" x2="123.3" y2="142.8"')
      expect(sticks[2]).to include('<line x1="460" y1="276" x2="460" y2="36"')
    end

    it "gives a peak without numeric intensity the default stick height" do
      svg = AsciiChem.parse("spectrum[ir]{400: broad}").to_svg
      expect(svg).to include("<desc>spectrum[ir] stick plot with 1 peaks; x: position, y: intensity</desc>")
      expect(svg.lines.grep(/stroke-width="1.5"/))
        .to eq(["  <line x1=\"258\" y1=\"276\" x2=\"258\" y2=\"36\" stroke=\"currentColor\" stroke-width=\"1.5\"/>\n"])
    end

    it "escapes title text and attribute values" do
      svg = AsciiChem.parse("spectrum[ir](title=A & B){400: 10}").to_svg
      expect(svg).to include('aria-label="spectrum[ir] — A &amp; B stick plot"')
      expect(svg).to include("<title>spectrum[ir] — A &amp; B stick plot</title>")
    end

    it "renders an empty spectrum with default 0..1 axes" do
      svg = AsciiChem.parse("spectrum[nmr]").to_svg
      expect(svg).to include("<desc>spectrum[nmr] stick plot with 0 peaks; x: position, y: intensity</desc>")
      expect(svg.lines.grep(/stroke-width="1.5"/)).to be_empty
    end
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

    it "converts JCAMP-DX input to spectrum text with --from jcamp" do
      out = run("convert", "-i", ir, "--from", "jcamp", "-t", "text")
      expect(out.strip).to eq(
        "spectrum[ir](title=Ethanol IR,xunits=1/CM,yunits=TRANSMITTANCE){\n  " \
        "400: 10\n  1000: 55.5\n  4000: 100\n}"
      )
    end

    it "accepts the jdx alias" do
      out = run("convert", "-i", ir, "--from", "jdx", "-t", "text")
      expect(out).to include("spectrum[ir]")
    end

    it "renders a spectrum as a stick plot with -t svg" do
      out = run("convert", "-i", ir, "--from", "jcamp", "-t", "svg")
      expect(out).to include('width="480" height="320"')
      expect(out).to include("<title>spectrum[ir] — Ethanol IR stick plot</title>")
      expect(out.lines.grep(/stroke-width="1.5"/).length).to eq(3)
    end
  end
end

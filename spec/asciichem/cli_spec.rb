# frozen_string_literal: true

require 'spec_helper'
require 'stringio'
require 'asciichem/cli'

RSpec.describe AsciiChem::Cli do
  # Runs the CLI in-process. CLI commands call Kernel#exit even on
  # success (lint exits 0 when clean); an uncaught SystemExit aborts
  # the whole RSpec run mid-suite (RSpec's at_exit then reports only
  # the examples executed so far — the TODO.impl/52 truncation bug).
  # Swallow it here; specs that assert on exit status call
  # described_class.start directly with raise_error(SystemExit).
  def run(*argv)
    original = $stdout
    $stdout = StringIO.new
    described_class.start(argv)
    $stdout.string
  rescue SystemExit
    $stdout.string
  ensure
    $stdout = original
  end

  describe 'convert' do
    it 'emits MathML by default' do
      out = run('convert', '-i', 'H_2O')
      expect(out).to include('<math')
      expect(out).to include('mathvariant="normal">H<')
    end

    it 'honours -t text' do
      out = run('convert', '-i', 'H_2O', '-t', 'text')
      expect(out.strip).to eq('H_2O')
    end

    it 'honours -t html' do
      out = run('convert', '-i', 'H_2O', '-t', 'html')
      expect(out.strip).to include('H<sub>2</sub>O')
    end

    it 'honours -t latex' do
      out = run('convert', '-i', 'H_2O', '-t', 'latex')
      expect(out.strip).to eq('\\ce{H2O}')
    end

    it 'honours -t svg' do
      out = run('convert', '-i', 'H_2O', '-t', 'svg')
      expect(out).to include('<svg')
    end

    it 'exits 1 on parse error' do
      expect { described_class.start(['convert', '-i', '   ']) }
        .to raise_error(SystemExit) do |e|
          expect(e.status).to eq(1)
        end
    end

    it 'exits 2 on unknown format' do
      expect { described_class.start(['convert', '-i', 'H', '-t', 'wav']) }
        .to raise_error(SystemExit) do |e|
          expect(e.status).to eq(2)
        end
    end
  end

  describe 'roundtrip' do
    it 'exits 0 when the input round-trips exactly' do
      expect { described_class.start(['roundtrip', '-i', 'H_2O']) }
        .to raise_error(SystemExit) do |e|
          expect(e.status).to eq(0)
        end
    end
  end

  describe 'version' do
    it 'prints the version' do
      out = run('version')
      expect(out.strip).to eq("asciichem #{AsciiChem::VERSION}")
    end
  end

  describe 'beyond-formulas constructs through CLI' do
    it 'converts a Crystal to MathML' do
      out = run('convert', '-i', 'crystal[NaCl](a=5.64,sg=Fm-3m){Na@f(0,0,0)}', '-t', 'mathml')
      expect(out).to include('<math')
      expect(out).to include('crystal')
    end

    it 'converts a Spectrum to HTML' do
      out = run('convert', '-i', %(spectrum[nmr](type=1H){1.2: 3H s "CH3"}), '-t', 'html')
      expect(out).to include('asciichem-spectrum')
    end

    it 'converts a Calculation to LaTeX' do
      out = run('convert', '-i', 'calc(b3lyp){energy: -234.5}', '-t', 'latex')
      expect(out).to include('\\text{calc}')
    end

    it 'converts a ZMatrix to text' do
      out = run('convert', '-i', "zmatrix{\n  C1\n  H2 C1 1.09\n}", '-t', 'text')
      expect(out).to include('zmatrix')
    end

    it 'converts a Mechanism to text' do
      out = run('convert', '-i', "mechanism{\n  step1: A -> B\n}", '-t', 'text')
      expect(out).to include('mechanism')
    end

    it 'lints CrystalSanityCheck errors via CLI' do
      expect { described_class.start(['lint', '-i', 'crystal[x](a=-1){Na@f(0,0,0)}']) }
        .to raise_error(SystemExit) do |e|
          expect(e.status).to eq(1)
        end
    end

    it 'lints ZMatrixReferenceCheck errors via CLI' do
      expect { described_class.start(['lint', '-i', "zmatrix{\n  H1 C2 1.0\n  C2\n}"]) }
        .to raise_error(SystemExit) do |e|
          expect(e.status).to eq(1)
        end
    end

    it 'round-trips a Crystal through CML via the CLI' do
      out = run('convert', '-i', 'crystal[NaCl](a=5.64,sg=Fm-3m){Na@f(0,0,0)}', '-t', 'cml')
      expect(out).to include('<cml')
      # ruby#167: Crystal rides the single aci: text channel (the
      # canonical text render), not a native wire duplicate.
      expect(out).to include('<aci:crystal position="0">')
      expect(out).to include('crystal[NaCl](a=5.64,sg=Fm-3m){Na@f(0,0,0)}</aci:crystal>')
    end
  end

  describe 'lint -f json' do
    it 'emits diagnostics as a JSON array' do
      out = run('lint', '-i', 'crystal[x](a=-1){Na@f(0,0,0)}', '-f', 'json')
      require 'yeptris/json'
      payload = Yeptris::JSON.load(out)
      expect(payload).to be_an(Array)
      expect(payload.first['severity']).to eq('error')
      expect(payload.first['message']).to match(/Crystal a must be positive/)
    end

    it 'emits an empty array when no diagnostics' do
      out = run('lint', '-i', 'H_2O', '-f', 'json')
      require 'yeptris/json'
      payload = Yeptris::JSON.load(out)
      expect(payload).to eq([])
    end
  end

  describe 'convert --from structure grammars' do
    it 'ingests SMILES and renders text' do
      expect(run('convert', '-i', 'CCO', '--from', 'smiles', '-t', 'text')).to eq("C-C-O\n")
    end

    it 'ingests SMILES and emits the wire form' do
      out = run('convert', '-i', 'c1ccccc1', '--from', 'smiles', '-t', 'model-json')
      expect(Yeptris::JSON.load(out)['nodes'][0]['nodes'][0]['aromatic']).to be(true)
    end

    it 'ingests SMILES and re-emits canonical SMILES' do
      expect(run('convert', '-i', 'CC(=O)OC1=CC=CC=C1C(=O)O', '--from', 'smiles', '-t', 'smiles'))
        .to eq("CC(=O)Oc1ccccc1C(=O)O\n")
    end

    it 'ingests a molfile from a file' do
      require 'tempfile'
      atom = lambda do |x, y, sym|
        format('%10.4f%10.4f%10.4f %-3s 0  0  0  0  0  0  0  0  0  0  0  0', x, y, 0.0, sym)
      end
      bond = ->(a, b) { format('%3d%3d%3d%3d  0  0  0  0  0  0  0', a, b, 1, 0) }
      file = Tempfile.new(['ethanol', '.mol'])
      file.write(
        ['ethanol', '  AsciiChem', '',
         '  3  2  0  0  0  0  0  0  0  0999 V2000',
         atom.call(-0.25, 0.375, 'C'), atom.call(0.4645, -0.0375, 'C'),
         atom.call(1.179, 0.375, 'O'),
         bond.call(1, 2), bond.call(2, 3), 'M  END'].join("\n") << "\n"
      )
      file.close
      out = run('convert', '-f', file.path, '--from', 'molfile', '-t', 'model-json')
      elements = Yeptris::JSON.load(out)['nodes'].flat_map do |m|
        m['nodes'].select { |n| n.is_a?(Hash) && n['type'] == 'atom' }.map { |n| n['element'] }
      end
      expect(elements).to eq(%w[C C O])
    ensure
      file&.unlink
    end

    it 'detects reaction SMILES from the smiles grammar and writes reaction SMILES' do
      expect(run('convert', '-i', '[CH3:1]O>>[CH3:1]C=O', '--from', 'smiles', '-t', 'reaction-smiles'))
        .to eq("[CH3:1]O>>[CH3:1]C=O\n")
    end

    it 'ingests reaction SMILES explicitly and renders canonical text' do
      expect(run('convert', '-i', 'CCO>O>C=O', '--from', 'reaction-smiles', '-t', 'text'))
        .to eq("C-C-O ->[O] C=O\n")
    end

    it 'accepts the SMILES-compatible SMARTS subset and rejects query features' do
      expect(run('convert', '-i', 'CC(=O)O', '--from', 'smarts', '-t', 'smiles')).to eq("CC(=O)O\n")
      expect { described_class.start(['convert', '-i', '*CC', '--from', 'smarts', '-t', 'text']) }
        .to raise_error(SystemExit)
    end

    it 'ingests multi-record SDF and emits one line per record' do
      require 'tempfile'
      sdf = AsciiChem.write_sdf([AsciiChem.parse_smiles('CCO'), AsciiChem.parse_smiles('c1ccccc1')])
      out = nil
      Tempfile.create(['two', '.sdf']) do |file|
        file.write(sdf)
        file.close
        out = run('convert', '-f', file.path, '--from', 'sdf', '-t', 'smiles')
      end
      expect(out.lines.map(&:chomp)).to eq(%w[CCO c1ccccc1])
    end

    it 'ingests XYZ and re-emits canonical XYZ' do
      xyz = "1\nmethane\nC 1.0 2.0 3.0\n"
      expect(run('convert', '-i', xyz, '--from', 'xyz', '-t', 'xyz'))
        .to eq("1\n\nC 1.000000 2.000000 3.000000\n")
    end

    it 'emits SDF and XYZ from structure grammars' do
      sdf = run('convert', '-i', 'CCO', '--from', 'smiles', '-t', 'sdf')
      expect(sdf).to include("M  END\n$$$$\n")
      xyz = run('convert', '-i', 'CCO', '--from', 'smiles', '-t', 'xyz')
      expect(xyz.lines.first).to eq("3\n")
    end

    it 'rejects an unknown --from grammar' do
      expect { described_class.start(['convert', '-i', 'CCO', '--from', 'inchi']) }
        .to raise_error(SystemExit)
    end
  end

  describe 'resolve and validate' do
    it 'validates identifier annotations offline' do
      out = run('validate', '-i', 'H_2O @cas("7732-18-5") @cas("50-7-8")')
      expect(out).to include('cas')
      expect(out).to include('ok')
      expect(out).to include('INVALID')
    end

    it 'reports when there are no annotations' do
      expect(run('validate', '-i', 'H_2O')).to match(/no identifier annotations/)
    end

    it 'resolves offline from a seeded cache entry' do
      require 'asciichem/resolver'
      require 'tmpdir'
      cache = AsciiChem::Resolver::Cache.new(dir: File.join(Dir.tmpdir, "asciichem-cli-#{rand(1e9)}"))
      fixture = File.read(File.expand_path('fixtures/resolver/pubchem/aspirin.json', File.dirname(__dir__)))
      fetcher = Struct.new(:body) do
        def get(_url, _headers = {}) = body
      end.new(fixture)
      AsciiChem::Resolver[:pubchem].new.resolve(value: 'aspirin', convention: 'name',
                                                fetch: fetcher, cache: cache)
      allow(AsciiChem::Resolver::Cache).to receive(:default).and_return(cache)
      out = run('resolve', '--name', 'aspirin', '-t', 'text')
      expect(out).to eq("2-acetyloxybenzoic acid\n")
    end

    it 'exits with an actionable error for unknown sources' do
      expect { described_class.start(['resolve', '--name', 'x', '--source', 'nope']) }
        .to raise_error(SystemExit)
    end
  end

  describe 'cite' do
    it 'emits a dataset bibitem from a seeded cache entry' do
      require 'asciichem/resolver'
      require 'tmpdir'
      cache = AsciiChem::Resolver::Cache.new(dir: File.join(Dir.tmpdir, "asciichem-cite-cli-#{rand(1e9)}"))
      fixture = File.read(File.expand_path('fixtures/resolver/pubchem/aspirin.json',
                                           File.dirname(__dir__)))
      fetcher = Struct.new(:body) do
        def get(_url, _headers = {}) = body
      end.new(fixture)
      AsciiChem::Resolver[:pubchem].new.resolve(value: 'aspirin', convention: 'name',
                                                fetch: fetcher, cache: cache)
      allow(AsciiChem::Resolver::Cache).to receive(:default).and_return(cache)
      out = run('cite', '--name', 'aspirin')
      expect(out).to include('type="dataset"')
      expect(out).to include('PubChem CID 2244')
    end

    it 'emits BibTeX, CSL-JSON, and RIS through --format' do
      require 'asciichem/resolver'
      require 'tmpdir'
      cache = AsciiChem::Resolver::Cache.new(dir: File.join(Dir.tmpdir, "asciichem-cite-cli-fmt-#{rand(1e9)}"))
      fixture = File.read(File.expand_path('fixtures/resolver/pubchem/aspirin.json',
                                           File.dirname(__dir__)))
      fetcher = Struct.new(:body) do
        def get(_url, _headers = {}) = body
      end.new(fixture)
      AsciiChem::Resolver[:pubchem].new.resolve(value: 'aspirin', convention: 'name',
                                                fetch: fetcher, cache: cache)
      allow(AsciiChem::Resolver::Cache).to receive(:default).and_return(cache)
      expect(run('cite', '--name', 'aspirin', '--format', 'bibtex')).to start_with("@misc{BSYNRYMUTXBXSQ-UHFFFAOYSA-N,\n")
      expect(JSON.parse(run('cite', '--name', 'aspirin', '-t', 'csl'))['type']).to eq('dataset')
      expect(run('cite', '--name', 'aspirin', '-t', 'ris')).to start_with("TY  - DATA\n")
    end
  end

  describe 'identity' do
    let(:stub_bin) { File.expand_path('fixtures/inchi/stub-inchi-1', File.dirname(__dir__)) }

    after { AsciiChem::Inchi.engine = nil }

    it 'derives InChI and InChIKey via --engine-bin' do
      out = run('identity', '-i', 'CC(=O)OC1=CC=CC=C1C(=O)O', '--from', 'smiles',
                '--engine-bin', stub_bin)
      expect(out).to eq(
        "InChI=1S/C9H8O4/c1-6(10)13-8-5-3-2-4-7(8)9(11)12/h2-5H,1H3,(H,11,12)\n" \
        "BSYNRYMUTXBXSQ-UHFFFAOYSA-N\n"
      )
    end

    it 'uses the configured engine when --engine-bin is absent' do
      AsciiChem::Inchi.engine = AsciiChem::Inchi::BinaryEngine.new(bin: stub_bin)
      out = run('identity', '-i', 'CCO', '--from', 'smiles')
      expect(out).to include('LFQSCWFLJHTTHZ-UHFFFAOYSA-N')
    end

    it 'uses the native engine when one is available' do
      unless AsciiChem::ChemomerLib.resolve
        skip 'no native chemomer engine (CHEMOMER_LIB unset, chemomer gem absent)'
      end

      out = run('identity', '-i', 'CCO', '--from', 'smiles')
      expect(out).to include('LFQSCWFLJHTTHZ-UHFFFAOYSA-N')
    end

    it 'exits 5 with install guidance when no engine is available' do
      skip 'a native chemomer engine is available' if AsciiChem::ChemomerLib.resolve

      expect { described_class.start(['identity', '-i', 'CCO', '--from', 'smiles']) }
        .to raise_error(SystemExit) { |e| expect(e.status).to eq(5) }
    end

    it 'prints a sequence identity for polymers, peptides, and nucleic acids' do
      out = run('identity', '-i', 'peptide(direction=N->C){Ala-Gly}')
      expect(out).to match(/\Asequence-sha256: [0-9a-f]{64}\nhelm: PEPTIDE1\{A\.G\}\$\$\$\$V2\.0\n\z/)

      out = run('identity', '-i', 'nucleic[DNA](direction=5->3){A-G-C-T}')
      expect(out).to include('sequence-sha256: ')
      expect(out).to include('helm: DNA1{d(A)P.d(G)P.d(C)P.d(T)P}$$$$V2.0')

      out = run('identity', '-i', 'polymer[PE](n=10){CH_2-CH_2}')
      expect(out).to match(/\Asequence-sha256: [0-9a-f]{64}\n\z/)
    end

    it 'derives InChI by expanding a biologic node with --expand' do
      out = run('identity', '-i', 'peptide(direction=N->C){Ala-Gly}',
                '--expand', '--engine-bin', stub_bin)
      expect(out).to include('sequence-sha256: ')
      expect(out).to include("helm: PEPTIDE1{A.G}$$$$V2.0\n")
      expect(out).to include("InChI=1S/C5H10N2O3/c1-3(6)5(10)7-2-4(8)9/h3H,2,6H2,1H3,(H,7,10)(H,8,9)/t3-/m0/s1\n")
      expect(out).to include("CXISPYVYMQWFLE-VKHMYHEASA-N\n")

      out = run('identity', '-i', 'polymer[PE](n=2,head=H,tail=H){CH_2-CH_2}',
                '--expand', '--engine-bin', stub_bin)
      expect(out).to include("InChI=1S/C4H10/c1-3-4-2/h3-4H2,1-2H3\n")
      expect(out).to include("IJDNQMDRQITEOD-UHFFFAOYSA-N\n")
    end

    it 'exits 5 when --expand cannot expand the biologic node' do
      err = StringIO.new
      original = $stderr
      $stderr = err
      begin
        described_class.start(['identity', '-i', 'polymer[PE](n=unknown){CH_2-CH_2}',
                               '--expand', '--engine-bin', stub_bin])
      rescue SystemExit => e
        expect(e.status).to eq(5)
      ensure
        $stderr = original
      end
      expect(err.string).to include('Identity error: cannot expand polymer')
    end
  end

  private

  def parsanol_loadable?
    @parsanol_loadable ||= begin
      require 'parsanol/parslet'
      true
    rescue LoadError
      false
    end
  end
end

# frozen_string_literal: true

require 'spec_helper'
require 'asciichem/citation'

RSpec.describe AsciiChem::Citation do
  let(:pubchem_fixture) { File.read(File.expand_path('../fixtures/resolver/pubchem/aspirin.json', __dir__)) }

  def aspirin_from(source_fixture, source)
    fetch = Struct.new(:body).new(source_fixture)
    def fetch.get(_url) = body
    adapter = AsciiChem::Resolver[source].new
    adapter.resolve(value: '50-78-2', convention: 'cas',
                    fetch: fetch,
                    cache: AsciiChem::Resolver::Cache.new(dir: "/tmp/asciichem-cite-#{rand(1e9)}"))
  end

  it 'builds a dataset-type bibitem from a resolved substance' do
    substance = aspirin_from(pubchem_fixture, :pubchem)
    xml = described_class.to_xml(substance)
    expect(xml).to include('type="dataset"')
    expect(xml).to include('2-acetyloxybenzoic acid')
    expect(xml).to include('PubChem CID 2244')
    expect(xml).to include('https://pubchem.ncbi.nlm.nih.gov/compound/2244')
    expect(xml).to match(/<date type="accessed">/)
  end

  it 'carries every identifier as keywords for cross-checking' do
    substance = aspirin_from(pubchem_fixture, :pubchem)
    xml = described_class.to_xml(substance)
    expect(xml).to include('inchikey=BSYNRYMUTXBXSQ-UHFFFAOYSA-N')
    expect(xml).to include('canonical-smiles=CC(=O)OC1=CC=CC=C1C(=O)O')
  end

  it 'cites Common Chemistry with its own profile and attribution' do
    cc_fixture = File.read(File.expand_path('../fixtures/resolver/common_chemistry/aspirin.json', __dir__))
    cc_fetch = Struct.new(:body).new(cc_fixture)
    def cc_fetch.get(_url, _headers = {}) = body
    substance = AsciiChem::Resolver::CommonChemistry.new.resolve(
      value: '50-78-2', convention: 'cas', fetch: cc_fetch,
      cache: AsciiChem::Resolver::Cache.new(dir: "/tmp/asciichem-cite-cc-#{rand(1e9)}")
    )
    xml = described_class.to_xml(substance)
    expect(xml).to include('CAS Common Chemistry')
    expect(xml).to include('CAS RN 50-78-2')
    expect(xml).to include('https://commonchemistry.cas.org/detail?cas_rn=50-78-2')
  end

  it 'carries the source attribution as a provenance note (licence terms survive into documents)' do
    substance = aspirin_from(pubchem_fixture, :pubchem)
    xml = described_class.to_xml(substance)
    expect(xml).to include('<note type="provenance">')
    expect(xml).to include('Retrieved from pubchem')
    expect(xml).to include('PubChem, U.S. National Library of Medicine')
  end

  it 'emits the CC BY-NC attribution for Common Chemistry results' do
    cc_fixture = File.read(File.expand_path('../fixtures/resolver/common_chemistry/aspirin.json', __dir__))
    cc_fetch = Struct.new(:body).new(cc_fixture)
    def cc_fetch.get(_url, _headers = {}) = body
    substance = AsciiChem::Resolver::CommonChemistry.new.resolve(
      value: '50-78-2', convention: 'cas', fetch: cc_fetch,
      cache: AsciiChem::Resolver::Cache.new(dir: "/tmp/asciichem-cite-cc-note-#{rand(1e9)}")
    )
    xml = described_class.to_xml(substance)
    expect(xml).to include('CAS Common Chemistry (CC BY-NC 4.0)')
  end

  it 'includes the source version in the provenance note when recorded' do
    provenance = AsciiChem::Resolver::Provenance.new(
      source: 'example', retrieved_at: '2026-11-10T00:00:00Z',
      source_version: '2026.11', attribution: 'Example Data Source'
    )
    substance = AsciiChem::Resolver::Substance.new(
      identifiers: [AsciiChem::Resolver::Identifier.new(
        value: '50-78-2', convention: 'cas', provenance: provenance
      )]
    )
    xml = described_class.to_xml(substance)
    expect(xml).to include('Retrieved from example; version 2026.11; Example Data Source')
  end

  it 'suppresses the provenance note when it would duplicate publisher/docid' do
    provenance = AsciiChem::Resolver::Provenance.new(
      source: 'example', retrieved_at: '2026-11-10T00:00:00Z'
    )
    substance = AsciiChem::Resolver::Substance.new(
      identifiers: [AsciiChem::Resolver::Identifier.new(
        value: '50-78-2', convention: 'cas', provenance: provenance
      )]
    )
    expect(described_class.to_xml(substance)).not_to include('<note')
  end

  it 'raises for substances without provenance' do
    bare = AsciiChem::Resolver::Substance.new(
      identifiers: [AsciiChem::Resolver::Identifier.new(value: '50-78-2', convention: 'cas')]
    )
    expect { described_class.bibitem(bare) }
      .to raise_error(AsciiChem::Error, /no provenance/)
  end

  describe '.for_molecule (the cite syntax)' do
    let(:cache) { AsciiChem::Resolver::Cache.new(dir: "/tmp/asciichem-cite-syntax-#{rand(1e9)}") }
    let(:fetch) do
      Struct.new(:body).new(File.read(File.expand_path('../fixtures/resolver/pubchem/aspirin.json', __dir__)))
    end

    def seeded_fetch(body)
      Struct.new(:body).new(body)
    end

    it 'parses @cite as a property annotation and round-trips it (zero grammar change)' do
      molecule = AsciiChem.parse('H_2O @name("water") @cite("pubchem")').nodes.first
      expect(molecule.to_text).to eq('H_2O @name("water") @cite("pubchem")')
      expect(molecule.properties.last.title).to eq('cite')
      expect(molecule.properties.last.value).to eq('pubchem')
    end

    it 'resolves and emits one bibitem per cited source' do
      body = File.read(File.expand_path('../fixtures/resolver/pubchem/aspirin.json', __dir__))
      fetcher = seeded_fetch(body)
      def fetcher.get(_url) = body
      molecule = AsciiChem.parse('H_2O @name("aspirin") @cite("pubchem")').nodes.first
      pairs = described_class.for_molecule(molecule, cache: cache, fetch: fetcher)
      expect(pairs.length).to eq(1)
      source, item = pairs.first
      expect(source).to eq('pubchem')
      expect(item.to_xml).to include('PubChem CID 2244')
    end

    it 'prefers registry identifiers over names for lookup' do
      captured = []
      fetcher = Struct.new(:captured) do
        def get(url, headers = {})
          captured << url
          nil
        end
      end.new(captured)
      molecule = AsciiChem.parse('H_2O @cas("50-78-2") @name("x") @cite("pubchem")').nodes.first
      described_class.for_molecule(molecule, cache: cache, fetch: fetcher)
      expect(captured.last).to include('/compound/name/50-78-2/')
    end

    it 'honors the sources allow-list (document-level limiting)' do
      routed = Struct.new(:pubchem, :common_chemistry, keyword_init: true) do
        def get(url, headers = {})
          url.include?('commonchemistry') ? common_chemistry : pubchem
        end
      end.new(
        pubchem: File.read(File.expand_path('../fixtures/resolver/pubchem/aspirin.json', __dir__)),
        common_chemistry: File.read(File.expand_path('../fixtures/resolver/common_chemistry/aspirin.json', __dir__))
      )
      molecule = AsciiChem.parse('H_2O @cas("50-78-2") @cite("pubchem") @cite("common_chemistry")').nodes.first
      unrestricted = described_class.for_molecule(molecule, cache: cache, fetch: routed)
      expect(unrestricted.map(&:first)).to contain_exactly('pubchem', 'common_chemistry')

      limited = described_class.for_molecule(molecule, cache: cache,
                                                       fetch: routed, sources: ['pubchem'])
      expect(limited.map(&:first)).to eq(['pubchem'])

      all_excluded = described_class.for_molecule(molecule, cache: cache,
                                                            fetch: routed, sources: ['opsin'])
      expect(all_excluded).to eq([])
    end

    it 'returns [] when there are no @cite annotations' do
      molecule = AsciiChem.parse('H_2O @cas("50-78-2")').nodes.first
      expect(described_class.for_molecule(molecule)).to eq([])
    end

    it 'raises an actionable error when nothing identifies the molecule' do
      molecule = AsciiChem.parse('H_2O @cite("pubchem")').nodes.first
      expect { described_class.for_molecule(molecule) }
        .to raise_error(AsciiChem::Error, /no resolvable identifier/i)
    end
  end

  describe 'citation format writers (#349)' do
    let(:substance) do
      fetch = Struct.new(:body).new(pubchem_fixture)
      def fetch.get(_url) = body
      AsciiChem::Resolver[:pubchem].new.resolve(
        value: '50-78-2', convention: 'cas', fetch: fetch,
        cache: AsciiChem::Resolver::Cache.new(dir: "/tmp/asciichem-cite-fmt-#{rand(1e9)}"),
        now: '2026-01-05T09:30:00Z'
      )
    end

    it 'writes a BibTeX @misc entry with deterministic InChIKey key, note, and URL' do
      bibtex = described_class.to_bibtex(substance)
      expect(bibtex).to start_with('@misc{BSYNRYMUTXBXSQ-UHFFFAOYSA-N,')
      expect(bibtex).to include('  title = {2-acetyloxybenzoic acid - PubChem, U.S. National Library of Medicine substance record},')
      expect(bibtex).to include('  year = {2026},')
      expect(bibtex).to include('  howpublished = {\url{https://pubchem.ncbi.nlm.nih.gov/compound/2244}},')
      expect(bibtex).to include('note = {PubChem CID 2244; source: pubchem; retrieved: 2026-01-05; Retrieved from pubchem; PubChem, U.S. National Library of Medicine}')
      expect(bibtex).to end_with("}")
    end

    it 'escapes LaTeX special characters in BibTeX field values' do
      provenance = AsciiChem::Resolver::Provenance.new(
        source: 'common_chemistry', retrieved_at: '2026-01-05T09:30:00Z',
        attribution: 'CAS Common Chemistry (CC BY-NC 4.0)'
      )
      sub = AsciiChem::Resolver::Substance.new(
        identifiers: [AsciiChem::Resolver::Identifier.new(
          value: '50-78-2', convention: 'cas', provenance: provenance
        )]
      )
      bibtex = described_class.to_bibtex(sub)
      expect(bibtex).to include('common\_chemistry')
      expect(bibtex).to start_with('@misc{common_chemistry:cas:50-78-2,')
    end

    it 'writes a CSL-JSON dataset item (valid JSON, fixed key order)' do
      item = JSON.parse(described_class.to_csl_json(substance))
      expect(item['id']).to eq('BSYNRYMUTXBXSQ-UHFFFAOYSA-N')
      expect(item['type']).to eq('dataset')
      expect(item['publisher']).to eq('PubChem, U.S. National Library of Medicine')
      expect(item['URL']).to eq('https://pubchem.ncbi.nlm.nih.gov/compound/2244')
      expect(item['accessed']).to eq('date-parts' => [[2026, 1, 5]])
      expect(item['keyword']).to include('inchikey=BSYNRYMUTXBXSQ-UHFFFAOYSA-N')
      expect(described_class.to_csl_json(substance)).to start_with('{"id":"BSYNRYMUTXBXSQ-UHFFFAOYSA-N","type":"dataset",')
    end

    it 'writes a RIS DATA record with the documented fields' do
      ris = described_class.to_ris(substance)
      lines = ris.split("\n")
      expect(lines[0]).to eq('TY  - DATA')
      expect(lines[1]).to start_with('TI  - 2-acetyloxybenzoic acid - ')
      expect(lines[2]).to eq('AU  - PubChem, U.S. National Library of Medicine')
      expect(lines[3]).to eq('PY  - 2026')
      expect(lines[4]).to eq('UR  - https://pubchem.ncbi.nlm.nih.gov/compound/2244')
      expect(lines[5]).to start_with('N1  - PubChem CID 2244; source: pubchem;')
      expect(lines[6]).to eq('ID  - BSYNRYMUTXBXSQ-UHFFFAOYSA-N')
      expect(lines).to include('KW  - inchikey=BSYNRYMUTXBXSQ-UHFFFAOYSA-N')
      expect(lines.last).to eq('ER  - ')
    end

    it 'dispatches through .write with relaton as the default' do
      expect(described_class.write(substance)).to eq(described_class.to_xml(substance))
      expect(described_class.write(substance, 'bibtex')).to eq(described_class.to_bibtex(substance))
      expect(described_class.write(substance, 'csl')).to eq(described_class.to_csl_json(substance))
      expect(described_class.write(substance, 'ris')).to eq(described_class.to_ris(substance))
      expect { described_class.write(substance, 'endnote') }
        .to raise_error(AsciiChem::Error, /unknown citation format/)
    end
  end
end

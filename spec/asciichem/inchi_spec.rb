# frozen_string_literal: true

require 'spec_helper'

RSpec.describe AsciiChem::Inchi do
  let(:stub_bin) { File.expand_path('../fixtures/inchi/stub-inchi-1', __dir__) }
  let(:ethanol) { AsciiChem.parse_smiles('CCO').nodes.first }
  let(:ethanol_inchi) { 'InChI=1S/C2H6O/c1-2-3/h3H,2H2,1H3' }
  let(:ethanol_inchikey) { 'LFQSCWFLJHTTHZ-UHFFFAOYSA-N' }

  after { described_class.engine = nil }

  describe '.identity_for' do
    it 'raises EngineMissingError with install guidance when no engine is configured' do
      expect { described_class.identity_for(ethanol) }
        .to raise_error(AsciiChem::EngineMissingError, /install the IUPAC InChI software/)
    end

    it 'derives identity through the configured engine' do
      described_class.engine = AsciiChem::Inchi::BinaryEngine.new(bin: stub_bin)
      identity = described_class.identity_for(ethanol)
      expect(identity.inchi).to eq(ethanol_inchi)
      expect(identity.inchikey).to eq(ethanol_inchikey)
    end

    it 'prefers an engine passed per call over the configured one' do
      described_class.engine = AsciiChem::Inchi::BinaryEngine.new(bin: 'not-a-binary-xyz')
      identity = described_class.identity_for(ethanol, engine: AsciiChem::Inchi::BinaryEngine.new(bin: stub_bin))
      expect(identity.inchi).to eq(ethanol_inchi)
    end
  end

  describe '.identity_of_molfile_for' do
    let(:molfile) { AsciiChem::Molfile.write(ethanol) }

    it 'raises EngineMissingError with install guidance when no engine is configured' do
      expect { described_class.identity_of_molfile_for(molfile) }
        .to raise_error(AsciiChem::EngineMissingError, /install the IUPAC InChI software/)
    end

    it 'reads the written molfile through the configured engine' do
      described_class.engine = AsciiChem::Inchi::BinaryEngine.new(bin: stub_bin)
      identity = described_class.identity_of_molfile_for(molfile)
      expect(identity.inchi).to eq(ethanol_inchi)
      expect(identity.inchikey).to eq(ethanol_inchikey)
    end
  end
end

RSpec.describe AsciiChem::Inchi::Engine do
  it 'declares both engine obligations abstract' do
    engine = described_class.new
    expect { engine.identity(nil) }.to raise_error(NotImplementedError, /#identity\b/)
    expect { engine.identity_of_molfile('') }
      .to raise_error(NotImplementedError, /#identity_of_molfile/)
  end
end

RSpec.describe AsciiChem::Inchi::BinaryEngine do
  let(:stub_bin) { File.expand_path('../fixtures/inchi/stub-inchi-1', __dir__) }
  let(:engine) { described_class.new(bin: stub_bin) }
  let(:ethanol) { AsciiChem.parse_smiles('CCO').nodes.first }
  let(:aspirin) { AsciiChem.parse_smiles('CC(=O)OC1=CC=CC=C1C(=O)O').nodes.first }

  it 'pipes the molecule through a molfile into the engine' do
    identity = engine.identity(aspirin)
    expect(identity.inchi).to eq('InChI=1S/C9H8O4/c1-6(10)13-8-5-3-2-4-7(8)9(11)12/h2-5H,1H3,(H,11,12)')
    expect(identity.inchikey).to eq('BSYNRYMUTXBXSQ-UHFFFAOYSA-N')
  end

  it 'implements the TODO.v2 10 engine interface' do
    expect(engine.to_inchi(ethanol)).to eq('InChI=1S/C2H6O/c1-2-3/h3H,2H2,1H3')
    expect(engine.to_inchikey(ethanol)).to eq('LFQSCWFLJHTTHZ-UHFFFAOYSA-N')
  end

  it 'reads a written molfile: the molfile leg of the pipe' do
    identity = engine.identity_of_molfile(AsciiChem::Molfile.write(aspirin))
    expect(identity.inchi).to eq('InChI=1S/C9H8O4/c1-6(10)13-8-5-3-2-4-7(8)9(11)12/h2-5H,1H3,(H,11,12)')
    expect(identity.inchikey).to eq('BSYNRYMUTXBXSQ-UHFFFAOYSA-N')
  end

  it 'raises EngineMissingError when the binary is not installed' do
    missing = described_class.new(bin: 'definitely-not-a-real-inchi-binary')
    expect { missing.identity(ethanol) }
      .to raise_error(AsciiChem::EngineMissingError, /definitely-not-a-real-inchi-binary.*not found/)
  end

  it 'raises when the engine exits non-zero' do
    benzene = AsciiChem.parse_smiles('c1ccccc1').nodes.first
    expect { engine.identity(benzene) }
      .to raise_error(AsciiChem::Error, /failed \(exit 1\)/)
  end

  it 'raises when the engine emits no InChI' do
    banner_only = File.expand_path('../fixtures/inchi/stub-inchi-1-banner-only', __dir__)
    expect { described_class.new(bin: banner_only).identity(ethanol) }
      .to raise_error(AsciiChem::Error, /produced no InChI/)
  end
end

RSpec.describe "InChI stereo layers (L3 slice 6)" do
  it "distinguishes enantiomers when a real InChI binary is available" do
    bin = ENV.fetch("ASCIICHEM_INCHI_BIN", nil)
    skip "set ASCIICHEM_INCHI_BIN to run the real-binary stereo check" unless bin

    engine = AsciiChem::Inchi::BinaryEngine.new(bin: bin)
    left = AsciiChem.parse_smiles("N[C@@H](C)C(=O)O").nodes.first
    right = AsciiChem.parse_smiles("N[C@H](C)C(=O)O").nodes.first
    expect(AsciiChem::Inchi.identity_for(left, engine: engine).inchi)
      .not_to eq(AsciiChem::Inchi.identity_for(right, engine: engine).inchi)
  end

  it "reads a first-atom mark and its mid-chain spelling as one hand" do
    bin = ENV.fetch("ASCIICHEM_INCHI_BIN", nil)
    skip "set ASCIICHEM_INCHI_BIN to run the real-binary stereo check" unless bin

    engine = AsciiChem::Inchi::BinaryEngine.new(bin: bin)
    identity = lambda do |source|
      AsciiChem::Inchi.identity_for(AsciiChem.parse_smiles(source).nodes.first,
                                    engine: engine).inchi
    end
    # RDKit: `[C@H](Cl)(F)C` is `Cl[C@@H](F)C`; PubChem's
    # (S)-bromochlorofluoromethane is `[C@H](F)(Cl)Br`
    # (`InChI=1S/CHBrClF/c2-1(3)4/h1H/t1-/m1/s1`).
    expect(identity.call("[C@H](N)(C)C(=O)O"))
      .to eq(identity.call("N[C@@H](C)C(=O)O"))
    expect(identity.call("[C@@H](N)(C)C(=O)O"))
      .to eq(identity.call("N[C@H](C)C(=O)O"))
    expect(identity.call("[C@H](F)(Cl)Br"))
      .to eq("InChI=1S/CHBrClF/c2-1(3)4/h1H/t1-/m1/s1")
  end

  it "reads every isotope of a wrapped property block" do
    # Nine isotopes ride two `M  ISO` lines; the reference reads none
    # of a single longer line (the recording that found this is the
    # breadth re-harvest's three deuterated triage rows).
    bin = ENV.fetch("ASCIICHEM_INCHI_BIN", nil)
    skip "set ASCIICHEM_INCHI_BIN to run the real-binary stereo check" unless bin

    engine = AsciiChem::Inchi::BinaryEngine.new(bin: bin)
    molecule = AsciiChem.parse_smiles("[13CH3]" + "[13CH2]" * 7 + "[13CH3]").nodes.first
    inchi = AsciiChem::Inchi.identity_for(molecule, engine: engine).inchi
    expect(inchi).to include("/i1+1,2+1,3+1,4+1,5+1,6+1,7+1,8+1,9+1")
  end
end

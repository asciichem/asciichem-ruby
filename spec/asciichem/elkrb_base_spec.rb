# frozen_string_literal: true

require 'spec_helper'

# The elkrb stereo base (layout: :elkrb) — the wedge reader reading
# over the elkrb backend's own coordinates. The fused-polycycle
# de-crowding base the breadth17 recordings used: the oracle must
# reproduce every recorded identifier, and a recorded-sample draw must
# keep its known regression class bounded (~3%: rows where the elkrb
# geometry reads `?` where the axis construction reads hands — the
# recorded fixtures stay drawn on the axis; the base is opt-in).
RSpec.describe 'elkrb stereo base (layout: :elkrb)' do
  let(:corpus) { ENV.fetch('ASCIICHEM_INCHI_TESTS', nil) }
  let(:engine) do
    if (bin = ENV.fetch('ASCIICHEM_INCHI_BIN', nil))
      AsciiChem::Inchi::BinaryEngine.new(bin: bin)
    elsif (lib = ENV.fetch('CHEMOMER_LIB', nil))
      AsciiChem::Inchi::NativeEngine.new(lib: lib)
    end
  end

  it 'reproduces every breadth17 identifier over the elkrb base' do
    skip 'set ASCIICHEM_INCHI_TESTS with the breadth17 fixture and an engine env' unless corpus && engine

    fixture = File.join(corpus, 'corpus/fixtures/identity-breadth17.json')
    skip "no breadth17 fixture at #{fixture}" unless File.exist?(fixture)

    rows = JSON.parse(File.read(fixture))
    expect(rows).not_to be_empty
    # The crossed-bond change (an unmarked double bond states its
    # undefined E/Z, V2000 stereo 3) moved two recordings: their
    # recording-time elkrb geometry read one unmarked bond SILENT
    # (collinear substituents — the reference omits it), where the
    # crossed code states explicit UNKNOWN (`?` in /b) for a stereo
    # candidate. Their recorded bytes and identifiers are untouched
    # (the corpus gates read those); the redraw divergence is the
    # documented residual — the undefined-geometry drawing decode.
    known_crossing_divergence = %w[
      identity/breadth17-4
      identity/breadth17-9
    ].freeze
    mismatches = rows.filter_map do |row|
      molecule = AsciiChem.parse_smiles(row.fetch('smiles')).nodes.first
      written = AsciiChem::Molfile.write(molecule, layout: :elkrb)
      identity = AsciiChem::Inchi.identity_of_molfile_for(written, engine: engine)
      next nil if identity.inchi == row.fetch('inchi')

      row.fetch('id')
    end
    expect(mismatches).to eq(known_crossing_divergence)
  end

  it 'keeps the recorded-sample disagreement bounded on the elkrb base' do
    corpus = ENV.fetch('ASCIICHEM_CORPUS', nil)
    bin = ENV.fetch('ASCIICHEM_INCHI_BIN', nil)
    skip 'set ASCIICHEM_CORPUS and ASCIICHEM_INCHI_BIN to run the sample check' unless corpus && bin

    engine = AsciiChem::Inchi::BinaryEngine.new(bin: bin)
    rows = Dir[File.join(corpus, 'identity-breadth10.json')]
           .flat_map { |path| JSON.parse(File.read(path)) }
    sample = rows.each_slice((rows.length / 100.0).ceil).map(&:first).first(100)
    expect(sample.length).to eq(100)

    agreeing = sample.count do |row|
      molecule = AsciiChem.parse_smiles(row.fetch('smiles')).nodes.first
      written = AsciiChem::Molfile.write(molecule, layout: :elkrb)
      identity = AsciiChem::Inchi.identity_of_molfile_for(written, engine: engine)
      identity.inchi == row.fetch('inchi')
    end
    # The known regression class (elkrb geometry reads `?` where the
    # axis reads hands) measured 4 of 120 recorded rows; the bound
    # keeps that class from growing silently.
    expect(agreeing).to be >= 95
  end
end

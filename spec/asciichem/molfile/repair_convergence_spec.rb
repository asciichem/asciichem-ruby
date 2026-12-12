# frozen_string_literal: true

require 'spec_helper'

# The writer's stereo-repair convergence on crowded fused rings:
# - a 3-ligand centre whose ligands sit inside a narrow arc (widest gap
#   beyond 200°) gets a reserved ligand swung into the widest gap after
#   the length-ratio gate clears, rather than staying unreadable;
# - a candidate already at its widest-gap midpoint (zero-step move) is
#   skipped so repair advances to a colliding neighbour instead of
#   spinning in place.
RSpec.describe 'molfile writer stereo repair convergence' do
  let(:engine) do
    if (bin = ENV.fetch('ASCIICHEM_INCHI_BIN', nil))
      AsciiChem::Inchi::BinaryEngine.new(bin: bin)
    elsif (lib = ENV.fetch('CHEMOMER_LIB', nil))
      AsciiChem::Inchi::NativeEngine.new(lib: lib)
    end
  end

  def marked_atom_indices(smiles)
    atoms = AsciiChem::Structure::Graph.build!(AsciiChem.parse_smiles(smiles).nodes.first).first
    atoms.each_index.select { |i| %w[TH1 TH2].include?(atoms[i].chirality) }
  end

  def molfile_geometry(molfile)
    lines = molfile.lines
    counts = lines[3]
    atom_count = counts[0, 3].to_i
    bond_count = counts[3, 3].to_i
    coords = lines[4, atom_count].map { |l| [l[0, 10].to_f, l[10, 10].to_f] }
    bonds = lines[4 + atom_count, bond_count].map do |l|
      [l[0, 3].to_i - 1, l[3, 3].to_i - 1, l[9, 3].to_i]
    end
    [coords, bonds]
  end

  def wedge_lift(center, from, stereo)
    return :up if from == center && stereo == 1
    return :down if from == center && stereo == 6

    :plane
  end

  def readable_parities(molfile, marked_indices)
    coords, bonds = molfile_geometry(molfile)
    marked_indices.to_h do |center|
      incident = bonds.select { |from, to, _| from == center || to == center }
      ligands = incident.map do |from, to, _|
        other = from == center ? to : from
        [coords[other][0] - coords[center][0], coords[other][1] - coords[center][1]]
      end
      lifts = incident.map { |from, _, stereo| wedge_lift(center, from, stereo) }
      [center, AsciiChem::Molfile::FlatParity.parity(ligands, lifts)]
    end
  end

  cases = {
    'steroid lactone (zero-step skip on elkrb base)' => {
      smiles: 'C[C@]12CCC3[C@H]([C@@H]1CC[C@@]24CCC(=O)O4)' \
              '[C@@H]([C@H](C5=CC(=O)CC[C@]35C)O)SC',
      layout: :elkrb,
      inchi: 'InChI=1S/C23H32O4S/c1-21-8-4-13(24)12-16(21)19(26)20(28-3)' \
             '18-14(21)5-9-22(2)15(18)6-10-23(22)11-7-17(25)27-23/' \
             'h12,14-15,18-20,26H,4-11H2,1-3H3/t14?,15-,18+,19-,20-,21+,22-,23+/m0/s1'
    },
    'steroid alcohol (bunched-arc rescue on axis base)' => {
      smiles: 'C[C@@H]1C[C@H]2[C@@H]3CCC4=CC(=O)CC[C@@H]4[C@H]3CC[C@@]2([C@H]1O)C',
      layout: true,
      inchi: 'InChI=1S/C19H28O2/c1-11-9-17-16-5-3-12-10-13(20)4-6-14(12)' \
             '15(16)7-8-19(17,2)18(11)21/h10-11,14-18,21H,3-9H2,1-2H3/' \
             't11-,14+,15-,16-,17+,18+,19+/m1/s1'
    },
    'rifamycin derivative (bunched-arc rescue on elkrb base)' => {
      smiles: 'C[C@H]1C=CC=C(C(=O)N=C2C(=CNN3CC(N(CC3C)CC4=CC=CC=C4)C)' \
              'C(=C5C(=C2O)C(=C(C6=C5C(=O)[C@](O6)(OC=C[C@@H]([C@H]([C@H](' \
              '[C@@H]([C@@H]([C@@H]([C@H]1O)C)O)C)OC(=O)C)C)OC)C)C)O)O)C',
      layout: :elkrb,
      inchi: 'InChI=1S/C51H66N4O12/c1-26-16-15-17-27(2)50(63)53-41-' \
             '36(22-52-55-24-28(3)54(23-29(55)4)25-35-18-13-12-14-19-35)' \
             '45(60)38-39(46(41)61)44(59)33(8)48-40(38)49(62)51(10,67-48)' \
             '65-21-20-37(64-11)30(5)47(66-34(9)56)32(7)43(58)31(6)42(26)57/' \
             'h12-22,26,28-32,37,42-43,47,52,57-61H,23-25H2,1-11H3/' \
             't26-,28?,29?,30+,31+,32+,37-,42-,43+,47+,51-/m0/s1'
    }
  }.freeze

  cases.each do |label, spec|
    it "draws every marked centre with a readable FlatParity for #{label}" do
      molecule = AsciiChem.parse_smiles(spec[:smiles]).nodes.first
      atoms = AsciiChem::Structure::Graph.build!(molecule).first
      marked = atoms.each_index.select { |i| %w[TH1 TH2].include?(atoms[i].chirality) }
      written = AsciiChem::Molfile.write(molecule, layout: spec[:layout])

      parities = readable_parities(written, marked)
      expect(parities.values).to all(be_an(Integer))
    end

    it "reproduces the recorded InChI for #{label}" do
      skip 'set CHEMOMER_LIB or ASCIICHEM_INCHI_BIN to run identity check' unless engine

      molecule = AsciiChem.parse_smiles(spec[:smiles]).nodes.first
      written = AsciiChem::Molfile.write(molecule, layout: spec[:layout])
      identity = AsciiChem::Inchi.identity_of_molfile_for(written, engine: engine)

      expect(identity.inchi).to eq(spec[:inchi])
    end
  end
end

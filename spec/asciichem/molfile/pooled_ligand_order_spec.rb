# frozen_string_literal: true

require 'spec_helper'

# The pooled writer's ligand-order offsets: `Atom#ligand_order` is
# component-local (the SMILES parser numbers atoms within its own
# molecule), while the pooled neighbors speak global indices — the
# ring-closure reordering parity must survive the translation, or
# every component after the first silently drops it and its
# ring-closure centres draw mirrored (the multi-component macrolide
# class: the S-adenosylmethionine record's ribose flipped at exactly
# the ring-closure centre when pooled behind its anion).
RSpec.describe 'the pooled writer ligand-order offsets' do
  sulfonium = 'C[S+](CC[C@@H](C(=O)O)N)C[C@@H]1[C@H]([C@H]([C@@H](O1)N2C=NC3=C(N=CN=C32)N)O)O'
  anion = 'CC1=CC=C(C=C1)S(=O)(=O)[O-]'

  def wedge_codes(molfile, atom_block_offset, atom_count)
    lines = molfile.lines
    bond_count = lines[3][3, 3].to_i
    lines[4 + atom_block_offset + atom_count, bond_count]
      .filter_map { |line| [line[0, 3].to_i, line[9, 3].to_i] if [1, 6].include?(line[9, 3].to_i) }
  end

  it 'draws a ring-closure centre identically alone and pooled behind another component' do
    alone = AsciiChem::Molfile.write(AsciiChem.parse_smiles(sulfonium).nodes.first, layout: true)
    formula = AsciiChem.parse_smiles([anion, sulfonium].join('.'))
    pooled = AsciiChem::Molfile.write(formula, layout: true)

    anion_atoms = AsciiChem::Molfile.write(AsciiChem.parse_smiles(anion).nodes.first, layout: true).lines[3][0, 3].to_i
    sulfonium_atoms = alone.lines[3][0, 3].to_i
    offset = anion_atoms

    alone_wedges = wedge_codes(alone, 0, sulfonium_atoms)
                .to_h { |atom, code| [atom, code] }
    pooled_wedges = wedge_codes(pooled, offset, sulfonium_atoms)
                  .to_h { |atom, code| [atom - offset, code] }

    expect(pooled_wedges).to eq(alone_wedges)
  end
end

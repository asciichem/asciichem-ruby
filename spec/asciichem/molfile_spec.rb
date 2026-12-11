# frozen_string_literal: true

require "spec_helper"

RSpec.describe AsciiChem::Molfile do
  def atom_line(x, y, z, sym)
    format("%10.4f%10.4f%10.4f %-3s 0  0  0  0  0  0  0  0  0  0  0  0", x, y, z, sym)
  end

  def atom_line_with(x, y, z, sym, parity: 0, valence: 0)
    format("%10.4f%10.4f%10.4f %-3s 0  0%3d  0  0%3d  0  0  0  0  0  0",
           x, y, z, sym, parity, valence)
  end

  def bond_line(a, b, type, stereo = 0)
    format("%3d%3d%3d%3d  0  0  0  0  0  0  0", a, b, type, stereo)
  end

  def counts_line(atoms, bonds)
    format("%3d%3d  0  0  0  0  0  0  0  0999 V2000", atoms, bonds)
  end

  def molfile(name, atom_lines, bond_lines, properties = [])
    ([name, "  AsciiChem", "", counts_line(atom_lines.length, bond_lines.length)] +
      atom_lines + bond_lines + properties + ["M  END"]).join("\n") << "\n"
  end

  let(:ethanol_molfile) do
    molfile("ethanol",
            [atom_line(-0.2500, 0.3750, 0.0, "C"),
             atom_line(0.4645, -0.0375, 0.0, "C"),
             atom_line(1.1790, 0.3750, 0.0, "O")],
            [bond_line(1, 2, 1), bond_line(2, 3, 1)])
  end

  let(:benzene_molfile) do
    molfile("benzene",
            [atom_line(-0.5000, 0.8660, 0.0, "C"),
             atom_line(0.5000, 0.8660, 0.0, "C"),
             atom_line(1.0000, 0.0000, 0.0, "C"),
             atom_line(0.5000, -0.8660, 0.0, "C"),
             atom_line(-0.5000, -0.8660, 0.0, "C"),
             atom_line(-1.0000, 0.0000, 0.0, "C")],
            [bond_line(1, 2, 4), bond_line(2, 3, 4), bond_line(3, 4, 4),
             bond_line(4, 5, 4), bond_line(5, 6, 4), bond_line(6, 1, 4)])
  end

  let(:ammonium_molfile) do
    molfile("ammonium",
            [atom_line(0.0000, 0.0000, 0.0, "N"),
             atom_line(0.9500, 0.0000, 0.0, "H"),
             atom_line(-0.4750, 0.8228, 0.0, "H"),
             atom_line(-0.4750, -0.8228, 0.0, "H"),
             atom_line(0.0000, 0.0000, 0.9500, "H")],
            [bond_line(1, 2, 1), bond_line(1, 3, 1), bond_line(1, 4, 1),
             bond_line(1, 5, 1)],
            ["M  CHG  1   1   1"])
  end

  describe ".parse" do
    it "parses atoms with coordinates and bonds" do
      molecule = described_class.parse(ethanol_molfile)
      atoms = molecule.nodes.grep(AsciiChem::Model::Atom)
      expect(atoms.map(&:element)).to eq(%w[C C O])
      expect(atoms.first.x2).to eq(-0.25)
      expect(atoms.first.y2).to eq(0.375)
      _atoms, edges = AsciiChem::Structure::Graph.build(molecule)
      expect(edges.length).to eq(2)
      expect(edges.map(&:kind)).to eq(%i[single single])
    end

    it "parses aromatic bond types" do
      _atoms, edges = AsciiChem::Structure::Graph.build(
        described_class.parse(benzene_molfile)
      )
      expect(edges.map(&:kind)).to all(eq(:aromatic))
      expect(edges.length).to eq(6)
    end

    it "parses M  CHG charges" do
      molecule = described_class.parse(ammonium_molfile)
      expect(molecule.nodes.first.charge).to eq("+")
    end

    it "parses wedges and hashes from bond stereo codes" do
      molfile = ethanol_molfile.sub("1  2  1  0", "1  2  1  1")
      _atoms, edges = AsciiChem::Structure::Graph.build(described_class.parse(molfile))
      expect(edges.first.kind).to eq(:wedge)
    end

    it "leaves a stereo code on a multiple bond no stereo" do
      # A wedge rides a single bond; the code on a double bond is not
      # one, and the bond keeps its order.
      molfile = ethanol_molfile.sub("2  3  1  0", "2  3  2  1")
      _atoms, edges = AsciiChem::Structure::Graph.build(described_class.parse(molfile))
      expect(edges.map(&:kind)).to eq(%i[single double])
    end

    it "rejects truncated atom blocks" do
      broken = ethanol_molfile.lines.take(5).join
      expect { described_class.parse(broken) }
        .to raise_error(AsciiChem::ParseError, /truncated atom block/i)
    end

    it "rejects a missing counts line" do
      expect { described_class.parse("not\na\nmolfile\n") }
        .to raise_error(AsciiChem::ParseError)
    end
  end

  describe ".write" do
    it "round-trips through parse/write/parse preserving structure" do
      source = AsciiChem.parse_smiles("CCO").nodes.first
      written = described_class.write(source, name: "ethanol")
      reparsed = described_class.parse(written)

      expect(reparsed.nodes.grep(AsciiChem::Model::Atom).map(&:element)).to eq(%w[C C O])
      _a, edges = AsciiChem::Structure::Graph.build(reparsed)
      expect(edges.map(&:kind)).to eq(%i[single single])
      expect(written).to include("M  END")
      expect(written.lines[0]).to eq("ethanol\n")
    end

    it "round-trips charges and aromatic bonds" do
      ammonium = described_class.parse(ammonium_molfile)
      written = described_class.write(ammonium)
      expect(written).to include("M  CHG  1   1   1")
      reparsed = described_class.parse(written)
      expect(reparsed.nodes.first.charge).to eq("+")

      benzene = described_class.parse(benzene_molfile)
      _atoms, edges = AsciiChem::Structure::Graph.build(
        described_class.parse(described_class.write(benzene))
      )
      expect(edges.map(&:kind)).to all(eq(:aromatic))
    end

    it "uses authored coordinates verbatim" do
      source = described_class.parse(ethanol_molfile)
      written = described_class.write(source)
      expect(written).to include("-0.2500")
    end

    it "computes coordinates when the model has none" do
      source = AsciiChem.parse_smiles("C1CCCCC1").nodes.first
      written = described_class.write(source)
      expect(written.lines[4]).to match(/\A\s+-?\d+\.\d{4}/)
    end

    it "draws a polycycle differently over the elkrb base" do
      # The elkrb base de-crowds the string-order axis's fused rings —
      # the fused-polycycle drawings that record (breadth17).
      molecule = AsciiChem.parse_smiles("C[C@]12CC[C@H]3[C@@H](CC[C@]4(C3=CC=C4C)C)[C@@H]1CC[C@@H]2O").nodes.first
      expect(described_class.write(molecule, layout: :elkrb))
        .not_to eq(described_class.write(molecule, layout: true))
    end

    it "draws a simple chain identically over both bases" do
      molecule = AsciiChem.parse_smiles("CCCCCC").nodes.first
      expect(described_class.write(molecule, layout: :elkrb))
        .to eq(described_class.write(molecule, layout: true))
    end

    it "raises for formula-only molecules" do
      expect { described_class.write(AsciiChem.parse("H_2O").nodes.first) }
        .to raise_error(AsciiChem::ParseError, /not a structure/i)
    end

    it "pools a formula's dot components into one molfile" do
      # The V2000 way to carry disconnected components in one file: the
      # components' atom/bond blocks concatenate with index offsets, the
      # property-line indexes offset with them (the acetate's charge at
      # 4, the sodium's at 5), and each component keeps its own layout
      # (cascading left to right). The reference InChI reads the
      # fragments as the formula's components — the salts/solvates the
      # breadth harvest could never record before this.
      formula = AsciiChem.parse_smiles("CC(=O)[O-].[Na+]")
      written = described_class.write(formula)
      counts = written.lines[3]
      expect(counts).to eq("#{counts_line(5, 3)}\n")
      expect(written.lines[4, 5].map { |line| line[31, 3].strip })
        .to eq(%w[C C O O Na])
      expect(written).to include("M  CHG  2   4  -1   5   1")
      # Each component lays on its own canvas: the sodium sits past
      # the acetate's rightmost atom.
      sodium_x = written.lines[8][0, 10].to_f
      organic_max_x = written.lines[4, 4].map { |line| line[0, 10].to_f }.max
      expect(sodium_x).to be > organic_max_x
    end

    it "pools a bond-free ion pair (single-atom components)" do
      # [Na+].[Cl-]: both components are single atoms with no bonds —
      # the no-bond guard applies per component, not to the pool.
      formula = AsciiChem.parse_smiles("[Na+].[Cl-]")
      written = described_class.write(formula)
      counts = written.lines[3]
      expect(counts).to eq("#{counts_line(2, 0)}\n")
      expect(written).to include("M  CHG  2   1   1   2  -1")
    end

    it "reads a multi-component molfile's fragments as dot components" do
      # The fragments split the way the SMILES reader splits dot
      # components: one Molecule each, under a Formula. The round trip
      # re-writes the same file.
      formula = AsciiChem.parse_smiles("CC(=O)[O-].[Na+]")
      text = described_class.write(formula)
      restored = described_class.parse(text)
      expect(restored).to be_a(AsciiChem::Model::Formula)
      expect(restored.nodes.length).to eq(2)
      acetate, sodium = restored.nodes.map { |molecule| AsciiChem::Structure::Graph.build!(molecule) }
      expect(acetate.first.map(&:element)).to eq(%w[C C O O])
      expect(acetate.first[3].charge).to eq("-")
      expect(sodium.first.map(&:element)).to eq(%w[Na])
      expect(sodium.first[0].charge).to eq("+")
      # The re-write pools the split fragments back; the atom order
      # within a fragment follows the Linearizer (the model's own
      # walk), so the byte comparison is per component.
      rewritten = described_class.write(restored)
      expect(rewritten.lines[3]).to eq(text.lines[3])
      expect(rewritten).to include("M  CHG  2   4  -1   5   1")
    end

    it "materializes aromatic bracket hydrogens as explicit H atoms" do
      # The V2000 H-count column is oracle-ignored and the valence
      # derivation does not hand aromatic atoms their H, so a pyrrole's
      # [nH] must cross as a real H atom (asciichem-ruby#181) — the
      # same posture as [2H].
      pyrrole = AsciiChem.parse_smiles("c1cc[nH]c1").nodes.first
      written = described_class.write(pyrrole)
      counts = written.lines[3]
      expect(counts).to eq("#{counts_line(6, 6)}\n")
      hydrogen_lines = written.lines[4, 6].select { |line| line[31, 3].strip == "H" }
      expect(hydrogen_lines.length).to eq(1)
      n_line = written.lines[4, 6].find { |line| line[31, 3].strip == "N" }
      expect(n_line).not_to be_nil
      expect(written).to include(bond_line(4, 6, 1))
    end

    it "leaves non-aromatic hydrogens to valence inference (no explicit atoms)" do
      # Recorded fixtures pin the alanine bytes: the stereocenter's H
      # derives by valence in every engine, so no explicit atom is
      # added for it.
      alanine = AsciiChem.parse_smiles("N[C@@H](C)C(=O)O").nodes.first
      written = described_class.write(alanine)
      counts = written.lines[3]
      expect(counts).to eq("#{counts_line(6, 5)}\n")
      expect(written.lines[4, 6].map { |line| line[31, 3].strip })
        .to eq(%w[N C C C O O])
    end

    it "wraps a property block at eight entries a line" do
      # The reference InChI reads no isotope of a longer line; the
      # continuation line carries the rest.
      molecule = AsciiChem.parse_smiles("[13CH3]" + "[13CH2]" * 7 + "[13CH3]").nodes.first
      written = described_class.write(molecule)
      iso = written.lines.select { |line| line.start_with?("M  ISO") }
      expect(iso.map { |line| line[6, 3].to_i }).to eq([8, 1])
      expect(described_class.write(described_class.parse(written))).to eq(written)
    end
  end

  describe "wedge perception (foreign drawings)" do
    let(:smiles) { AsciiChem::Smiles }

    # RDKit's block for L-alanine, its parity column carrying a value
    # (2) that is not the drawing's bond-order parity: the hand is the
    # hash on the C-N bond, and the parity column must not be read.
    let(:alanine_block) do
      molfile("alanine",
              [atom_line(1.5, -1.2990, 0.0, "N"),
               atom_line_with(0.75, 0.0, 0.0, "C", parity: 2),
               atom_line(1.5, 1.2990, 0.0, "C"),
               atom_line(-0.75, 0.0, 0.0, "C"),
               atom_line(-1.5, 1.2990, 0.0, "O"),
               atom_line(-1.5, -1.2990, 0.0, "O")],
              [bond_line(1, 2, 1), bond_line(2, 3, 1, 6), bond_line(2, 4, 1),
               bond_line(4, 5, 2), bond_line(4, 6, 1)])
    end

    # RDKit's block for methyl phenyl sulfoxide: the centre's fourth
    # ligand is a lone pair, its valence column stating 4 (a triple
    # bond's worth — C, O and the ring add to four).
    let(:sulfoxide_block) do
      molfile("sulfoxide",
              [atom_line(2.5833, -1.2990, 0.0, "C"),
               atom_line_with(1.8333, 0.0, 0.0, "S", valence: 4),
               atom_line(2.5833, 1.2990, 0.0, "O"),
               atom_line(0.3333, 0.0, 0.0, "C"),
               atom_line(-0.4167, 1.2990, 0.0, "C"),
               atom_line(-1.9167, 1.2990, 0.0, "C"),
               atom_line(-2.6667, 0.0, 0.0, "C"),
               atom_line(-1.9167, -1.2990, 0.0, "C"),
               atom_line(-0.4167, -1.2990, 0.0, "C")],
              [bond_line(2, 1, 1, 1), bond_line(2, 3, 2), bond_line(2, 4, 1),
               bond_line(4, 5, 2), bond_line(5, 6, 1), bond_line(6, 7, 2),
               bond_line(7, 8, 1), bond_line(8, 9, 2), bond_line(9, 4, 1)])
    end

    it "reads the hand off the wedge and folds the wedge into a single bond" do
      molecule = described_class.parse(alanine_block)
      _atoms, edges = AsciiChem::Structure::Graph.build(molecule)
      expect(edges.map(&:kind)).not_to include(:hash, :wedge)
      expect(molecule.to_smiles)
        .to eq(smiles.parse("N[C@@H](C)C(=O)O").nodes.first.to_smiles)
    end

    it "gives a perceived three-ligand centre its implicit hydrogen" do
      molecule = described_class.parse(alanine_block)
      centre = AsciiChem::Structure::Graph.build(molecule).first.find(&:chirality)
      expect(centre.hydrogens).to eq(1)
    end

    it "keeps a lone-pair centre hydrogen-free" do
      molecule = described_class.parse(sulfoxide_block)
      expect(molecule.to_smiles)
        .to eq(smiles.parse("C[S@](=O)c1ccccc1").nodes.first.to_smiles)
    end
  end
end

RSpec.describe "molfile stereo (L3 slice 6)" do
  subject(:molfile) { AsciiChem::Molfile }
  let(:smiles) { AsciiChem::Smiles }

  it "writes neither the deprecated parity nor the query hydrogen-count column" do
    molecule = smiles.parse("N[C@@H](C)C(=O)O").nodes.first
    text = molfile.write(molecule)
    chiral_line = text.lines[5] # atom 2, the [C@@H]
    expect(chiral_line[31, 3].strip).to eq("C")
    # The hand is the wedge's: the atom stereo-parity column stays 0.
    expect(chiral_line[39, 3].to_i).to eq(0)
    # The hydrogen count is a query field (RDKit reads any nonzero as
    # a query atom and drops the implicit hydrogen); it stays 0 too.
    expect(chiral_line[42, 3].to_i).to eq(0)
    # The stated hydrogen rides the valence column: three bonds + H.
    expect(chiral_line[48, 3].to_i).to eq(4)
  end

  it "round-trips both alanine enantiomers through molfile" do
    %w[N[C@@H](C)C(=O)O N[C@H](C)C(=O)O].each do |source|
      molecule = smiles.parse(source).nodes.first
      restored = molfile.parse(molfile.write(molecule))
      expect(restored.to_smiles).to eq(source)
    end
  end

  it "keeps enantiomers distinct after the molfile leg" do
    first = smiles.parse("N[C@@H](C)C(=O)O").nodes.first
    second = smiles.parse("N[C@H](C)C(=O)O").nodes.first
    restored = molfile.parse(molfile.write(first))
    expect(restored.to_smiles).not_to eq(molfile.parse(molfile.write(second)).to_smiles)
  end

  it "carries stated hydrogens through the valence column" do
    { "C[CH3]" => [nil, 3], "[NH4+]" => [4], "[NH2-]" => [2] }.each do |source, want|
      molecule = smiles.parse(source).nodes.first
      restored = molfile.parse(molfile.write(molecule))
      atoms = AsciiChem::Structure::Graph.build!(restored).first
      expect(atoms.map(&:hydrogens)).to eq(want), source
    end
  end

  it "documents the V2000 directional-bond loss (E/Z)" do
    # V2000 encodes E/Z through coordinates + double-bond stereo
    # codes, not single-bond direction flags: the model's
    # Bond#direction is not representable without stereo-aware
    # geometry. The loss is asserted, not silent.
    molecule = smiles.parse("F/C=C/F").nodes.first
    restored = molfile.parse(molfile.write(molecule))
    expect(restored.to_smiles).to eq("FC=CF")
  end
end

RSpec.describe 'Structure::Graph.build! (structure writers)' do
  def build(kind, source)
    molecule = (kind == :smiles ? AsciiChem.parse_smiles(source) : AsciiChem.parse(source)).nodes.first
    AsciiChem::Structure::Graph.build!(molecule)
  end

  it 'accepts fully bonded SMILES models across branch boundaries' do
    atoms, edges = build(:smiles, 'CC(=O)O')
    expect(atoms.map(&:element)).to eq(%w[C C O O])
    expect(edges.length).to eq(3)
  end

  it 'treats an explicit salt as separate single-atom components' do
    molecules = AsciiChem.parse_smiles('[Na+].[Cl-]').nodes
    expect(molecules.length).to eq(2)
    molecules.each do |molecule|
      atoms, edges = AsciiChem::Structure::Graph.build!(molecule)
      expect(atoms.length).to eq(1)
      expect(edges).to be_empty
    end
  end

  it 'declines formula-style adjacency instead of fragmenting silently' do
    expect { build(:text, 'CCO') }
      .to raise_error(AsciiChem::ParseError, /adjacent atoms have no explicit bond token/)
  end

  it 'declines undashed mixtures that would silently lose ring bonds' do
    # C1=CC=CC=C1 carries only its double bonds + one ring closure as
    # explicit tokens; the undashed spacers would fragment the ring.
    expect { build(:text, 'C1=CC=CC=C1') }
      .to raise_error(AsciiChem::ParseError, /adjacent atoms have no explicit bond token/)
  end

  it 'keeps the tolerant build usable for the linter' do
    molecule = AsciiChem.parse('CCO').nodes.first
    atoms, edges = AsciiChem::Structure::Graph.build(molecule)
    expect(atoms.length).to eq(3)
    expect(edges).to be_empty
  end

  describe "directional-bond layout (the E/Z writer layer)" do
    def written(smiles)
      AsciiChem::Molfile.write(AsciiChem.parse_smiles(smiles).nodes.first)
    end

    def side_of_axis(molfile, axis_from, axis_to, substituent)
      lines = molfile.lines
      ax = lines[axis_from + 4][0, 10].to_f
      ay = lines[axis_from + 4][10, 10].to_f
      bx = lines[axis_to + 4][0, 10].to_f
      by = lines[axis_to + 4][10, 10].to_f
      ux = lines[substituent + 4][0, 10].to_f
      uy = lines[substituent + 4][10, 10].to_f
      (bx - ax) * (uy - ay) - (by - ay) * (ux - ax)
    end

    it "draws C/C=C/C trans: the substituents on opposite sides" do
      molfile = written("C/C=C/C")
      expect(side_of_axis(molfile, 1, 2, 0) * side_of_axis(molfile, 1, 2, 3)).to be_negative
    end

    it "draws C/C=C\\C cis: the substituents on the same side" do
      molfile = written("C/C=C\\C")
      expect(side_of_axis(molfile, 1, 2, 0) * side_of_axis(molfile, 1, 2, 3)).to be_positive
    end

    describe "the crossed-bond code on unmarked double bonds" do
      def stereo_codes(smiles)
        molfile = AsciiChem::Molfile.write(AsciiChem.parse_smiles(smiles).nodes.first, layout: true)
        lines = molfile.lines
        atom_count = lines[3][0, 3].to_i
        bond_count = lines[3][3, 3].to_i
        lines[4 + atom_count, bond_count].map { |line| line[9, 3].to_i }
      end

      it "crosses an unmarked stereogenic double bond (the SMILES said nothing)" do
        # The record's identifier carries no /b for an unmarked bond;
        # a real-angle drawing would define one and the oracle would
        # read a phantom layer (the breadth16-18 triage's dominant
        # class). The crossed code states the undefined-ness instead.
        expect(stereo_codes("CC=C(CO)C(=O)O").max).to eq(3)
      end

      it "leaves a direction-marked double bond to its drawn side" do
        expect(stereo_codes("C/C=C/C")).to eq([0, 0, 0])
      end
    end

    it "draws F/C=C/F trans and F/C=C\\F cis" do
      trans = written("F/C=C/F")
      expect(side_of_axis(trans, 1, 2, 0) * side_of_axis(trans, 1, 2, 3)).to be_negative
      cis = written("F/C=C\\F")
      expect(side_of_axis(cis, 1, 2, 0) * side_of_axis(cis, 1, 2, 3)).to be_positive
    end

    it "draws a conjugated diene on both axes" do
      molfile = written("C/C=C/C=C/C")
      expect(side_of_axis(molfile, 1, 2, 0) * side_of_axis(molfile, 1, 2, 3)).to be_negative
      expect(side_of_axis(molfile, 3, 4, 2) * side_of_axis(molfile, 3, 4, 5)).to be_negative
    end

    it "leaves models without directional bonds untouched" do
      expect(written("CCO")).to include(" 1  2  1  0")
    end

    it "emits finite coordinates when the no-layout E/Z axis is degenerate" do
      # The axis atoms both sit at the origin under layout: false —
      # the perpendicular placement must not divide by the zero
      # length and write NaN fields (the oracle declines NaN
      # geometry while engines disagree about it — #233).
      molfile = AsciiChem::Molfile.write(
        AsciiChem.parse_smiles("C/C=C/C").nodes.first, layout: false
      )
      coordinates = molfile.lines[4, 4].flat_map do |line|
        [line[0, 10].to_f, line[10, 10].to_f]
      end
      expect(coordinates).to all(satisfy(&:finite?))
      expect(molfile).not_to include("NaN")
    end
  end
end

RSpec.describe "molfile stereo (laid drawings read back)" do
  # The reader's view of a written centre: its neighbours, their
  # offsets and how each bond lifts.
  def geometry(molfile, center)
    lines = molfile.lines
    atoms = lines[3][0, 3].to_i
    bonds = lines[3][3, 3].to_i
    xy = lines[4, atoms].map { |line| [line[0, 10].to_f, line[10, 10].to_f] }
    neighbors = []
    lifts = []
    lines[4 + atoms, bonds].each do |line|
      from = line[0, 3].to_i - 1
      to = line[3, 6].to_i - 1
      code = line[9, 3].to_i
      next unless from == center || to == center

      neighbors << (from == center ? to : from)
      lifts << (from == center ? { 1 => :up, 6 => :down }.fetch(code, :plane) : :plane)
    end
    cx, cy = xy[center]
    [neighbors, neighbors.map { |n| [xy[n][0] - cx, xy[n][1] - cy] }, lifts]
  end

  def reading(molfile, center)
    _, ligands, lifts = geometry(molfile, center)
    AsciiChem::Molfile::FlatParity.parity(ligands, lifts)
  end

  def written(smiles)
    AsciiChem.parse_smiles(smiles).nodes.first.to_molfile
  end

  it "draws a four-ligand centre so the reader sees the SMILES hand" do
    # RDKit reads the SMILES centre as R and the oracle reads this
    # drawing as the same hand (PubChem's `/t8-/m1/s1`): TH1 over four
    # drawn ligands reads odd, its enantiomer even.
    expect(reading(written("COC1=C(C(=O)[C@](C1)(C(=O)OC)O)Br"), 6)).to eq(1)
    expect(reading(written("COC1=C(C(=O)[C@@](C1)(C(=O)OC)O)Br"), 6)).to eq(2)
  end

  it "keeps two ring digits on a chiral atom in digit order" do
    molecule = AsciiChem.parse_smiles("C[C@]12CC[C@H](C1(C)C)C[C@H]2NC(=O)N").nodes.first
    centre = molecule.nodes.find do |node|
      node.is_a?(AsciiChem::Model::Atom) && node.ligand_order&.length == 4
    end
    expect(centre.ligand_order).to eq([0, 5, 9, 2])

    molfile = AsciiChem::Molfile.write(molecule)
    expect(reading(molfile, 1)).to eq(1)
    expect(reading(molfile, 4)).to eq(2)
    expect(reading(molfile, 9)).to eq(1)
  end

  it "turns reserved ligands apart until every centre reads" do
    # A cyclobutane whose two centres are each other's ligands: left on
    # the string-order axis, two ligands share a ray and the reader
    # records the centre undefined.
    molfile = written("C[C@@H]1C[C@H]1C(=O)NCCC(=O)OC2=CC=C(C=C2)N(C)S(=O)(=O)C3=CC4=CC=CC=C4C=C3")
    expect(reading(molfile, 1)).to eq(2)
    expect(reading(molfile, 3)).to eq(1)
  end

  it "round-trips a first-atom centre through its laid drawing" do
    # A centre that starts its component draws its hand like any
    # other (RDKit's first-atom rule is the parser's and writer's
    # concern, not the drawing's); the reader recovers it from the
    # wedge.
    %w{[C@H](F)(Cl)Br [C@@H](N)(C)C(=O)O [C@H]1(C(=NN=N1)Br)Br [C@](N)(O)(C)C(=O)}.each do |source|
      molecule = AsciiChem.parse_smiles(source).nodes.first
      restored = AsciiChem::Molfile.parse(written(source))
      expect(restored.to_smiles).to eq(molecule.to_smiles), source
    end
  end

  it "wedges a hypervalent centre on a single bond, never on its oxo bond" do
    # A wedge rides a single bond; on the S=O bond no reader took the
    # hand and the bond itself read back single.
    %w{C[S@](=O)c1ccccc1 C[S@@](=O)c1ccccc1}.each do |source|
      molecule = AsciiChem.parse_smiles(source).nodes.first
      molfile = AsciiChem::Molfile.write(molecule)
      counts = molfile.lines[3]
      wedged = molfile.lines[4 + counts[0, 3].to_i, counts[3, 6].to_i]
                      .select { |line| [1, 6].include?(line[9, 3].to_i) }
      expect(wedged.length).to eq(1)
      expect(wedged.first[6, 3].to_i).to eq(1)
      expect(AsciiChem::Molfile.parse(molfile).to_smiles).to eq(molecule.to_smiles), source
    end
  end
end

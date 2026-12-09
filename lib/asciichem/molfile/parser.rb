# frozen_string_literal: true

module AsciiChem
  module Molfile
    # V2000 molfile → Model::Molecule. Fixed-format blocks: header
    # (3 lines), counts line, atom block, bond block, property block.
    # Charges come from `M  CHG`, isotopes from the mass-difference
    # field or `M  ISO`, bond stereo codes 1/6 become wedge/hash.
    # Tetrahedral chirality is read off the wedges and the
    # coordinates; a stated hydrogen count rides the valence column.
    class Parser
      def initialize(text)
        @lines = text.lines.map(&:chomp)
        @valence_codes = []
      end

      def parse
        raise ParseError, "molfile too short" if @lines.length < 5

        atom_field = field(3, 0, 3)
        bond_field = field(3, 3, 3)
        unless atom_field.match?(/\A\d+\z/) && bond_field.match?(/\A\d+\z/)
          raise ParseError, "malformed counts line: #{@lines[3].inspect}"
        end
        atom_count = atom_field.to_i
        bond_count = bond_field.to_i

        atoms = parse_atoms(atom_count)
        bonds = parse_bonds(bond_count)
        apply_valence_hydrogens!(atoms, bonds)
        perceive_wedges!(atoms, bonds)
        properties = parse_properties

        apply_legacy_charge!(atoms)
        apply_charges!(atoms, properties[:charges])
        apply_isotopes!(atoms, properties[:isotopes])

        adjacency = Array.new(atoms.length) { {} }
        bonds.each do |bond|
          adjacency[bond[:from]][bond[:to]] = bond[:kind]
          adjacency[bond[:to]][bond[:from]] = bond[:kind]
        end

        # V2000 carries aromaticity on bonds (type 4); the model
        # carries it on atoms and bonds, so atoms touching an
        # aromatic bond are marked aromatic.
        bonds.each do |bond|
          next unless bond[:kind] == :aromatic

          atoms[bond[:from]].aromatic = true
          atoms[bond[:to]].aromatic = true
        end

        # A multi-component file's disconnected fragments split into
        # the formula's dot components (one Molecule each, like the
        # SMILES reader's); a single-fragment file keeps the file's own
        # atom order — the Linearizer's input every consumer pins.
        fragments = connected_fragments(atoms, adjacency)
        if fragments.length == 1
          Model::Molecule.new(
            nodes: Structure::Linearizer.new(atoms: atoms, edges: adjacency_to_edges(adjacency)).nodes
          )
        else
          molecules = fragments.map do |fragment_atoms, fragment_adjacency|
            Model::Molecule.new(
              nodes: Structure::Linearizer.new(atoms: fragment_atoms,
                                               edges: adjacency_to_edges(fragment_adjacency)).nodes
            )
          end
          Model::Formula.new(nodes: molecules)
        end
      end

      private

      def field(line_index, start, length)
        (@lines[line_index] || "")[start, length].to_s.strip
      end

      def parse_atoms(count)
        (1..count).map do |i|
          line_index = 3 + i
          line = @lines[line_index]
          raise ParseError, "truncated atom block (expected #{count} atoms)" if line.nil?

          x = line[0, 10].to_f
          y = line[10, 10].to_f
          z = line[20, 10].to_f
          element = line[31, 3].to_s.strip
          mass_diff = line[34, 2].to_i
          raise ParseError, "atom #{i} has no element symbol" if element.empty?

          Model::Atom.new(
            element: element,
            x2: x, y2: y, z2: z,
            isotope: isotope_from_mass_diff(element, mass_diff),
            hydrogens: hydrogens_from_hcount(line[42, 3].to_i)
          ).tap { @valence_codes[i - 1] = line[48, 3].to_i }
        end
      end

      def parse_bonds(count)
        (1..count).map do |i|
          line = @lines[3 + atoms_count + i]
          raise ParseError, "truncated bond block (expected #{count} bonds)" if line.nil?

          from = line[0, 3].to_i - 1
          to = line[3, 3].to_i - 1
          type = line[6, 3].to_i
          stereo = line[9, 3].to_i
          raise ParseError, "bond #{i} has out-of-range atom indexes" if from.negative? || to.negative?

          { from: from, to: to, kind: bond_kind(type, stereo) }
        end
      end

      def parse_properties
        charges = {}
        isotopes = {}
        @lines.each do |line|
          if line.start_with?("M  CHG")
            parts = line[6..].split
            _count = parts[0].to_i
            parts[1..].each_slice(2) do |idx, charge|
              charges[idx.to_i - 1] = charge.to_i if idx && charge
            end
          elsif line.start_with?("M  ISO")
            parts = line[6..].split
            parts[1..].each_slice(2) do |idx, mass|
              isotopes[idx.to_i - 1] = mass.to_i if idx && mass
            end
          end
        end
        { charges: charges, isotopes: isotopes }
      end

      def bond_kind(type, stereo)
        # A wedge or hash rides a single bond; a stereo code on a
        # multiple bond carries no stereo and leaves the bond its type.
        return :wedge if stereo == 1 && type == 1
        return :hash if stereo == 6 && type == 1

        { 1 => :single, 2 => :double, 3 => :triple, 4 => :aromatic }[type] ||
          raise(ParseError, "unsupported molfile bond type #{type}")
      end

      # Pre-CHG charge column (0-based 36, 3): nonzero values 1..4
      # mean +1..+4, 5..7 mean -1..-3. `M  CHG` overrides.
      def apply_legacy_charge!(atoms)
        (1..field(3, 0, 3).to_i).each do |i|
          code = field(3 + i, 36, 3).to_i
          next if code.zero?

          charge = code <= 4 ? code : 4 - code
          sign = charge.negative? ? "-" : "+"
          atoms[i - 1].charge = charge.abs == 1 ? sign : "#{charge.abs}#{sign}"
        end
      end

      def apply_charges!(atoms, charges)
        charges.each do |index, value|
          sign = value.negative? ? "-" : "+"
          atoms[index].charge = value.abs == 1 ? sign : "#{value.abs}#{sign}"
        end
      end

      def apply_isotopes!(atoms, isotopes)
        isotopes.each do |index, mass|
          atoms[index].isotope = mass.to_s
        end
      end

      # Mass difference encodes isotopes relative to the rounded
      # average mass; mapping it unambiguously requires isotope
      # tables, so v1 defers isotopes to the explicit `M  ISO` block.
      def isotope_from_mass_diff(_element, mass_diff)
        nil
      end

      # MDL H-count code: 0 default, 1 H0, 2 H1, 3 H2, ... (the
      # historical query column; older files carry it).
      def hydrogens_from_hcount(code)
        code >= 1 ? code - 1 : nil
      end

      # A stated hydrogen count rides the valence column: the total
      # valence (bond order sum plus hydrogens) that every reader
      # honours, where the query-only hydrogen-count column does not
      # reach the reference.
      def apply_valence_hydrogens!(atoms, bonds)
        atoms.each_with_index do |atom, index|
          next unless atom.hydrogens.nil?

          code = @valence_codes[index].to_i
          next if code.zero?

          atom.hydrogens = stated_hydrogens(index, code, bonds)
        end
      end

      # 15 states zero hydrogens; a total equal to the bond order sum
      # states zero too (the column is the atom's whole valence, so
      # nothing is left for hydrogen — `[B]C` reads back a bracket
      # boron, not a boron left to the valence rule), and a total
      # below it is inconsistent — unstated. Aromatics are the
      # reader's to assign, so their codes are not interpreted here.
      def stated_hydrogens(index, code, bonds)
        return 0 if code == ZERO_VALENCE
        return nil if touches_aromatic?(index, bonds)

        count = code - bond_order_sum(index, bonds)
        count.negative? ? nil : count
      end

      # Tetrahedral chirality is read off the wedges: a bond's first
      # atom is its narrow end, its code a lift (1 up, 6 down), and
      # the remaining ligands lie in the plane. The reading — the
      # same [FlatParity] the writer chooses each wedge by — is taken
      # over the bond block's neighbour order, recorded with that
      # order as the atom's ligand order so the writers fold their own
      # reordering against it. A drawing the reading declines leaves
      # the wedge a bond.
      def perceive_wedges!(atoms, bonds)
        wedges_by_centre(bonds).each do |centre, wedge_indexes|
          # Two wedges at one centre state an ambiguous drawing: leave
          # the bonds as they are.
          next unless wedge_indexes.length == 1

          neighbours = bond_neighbours(centre, bonds)
          next unless [3, 4].include?(neighbours.length)

          bond = bonds[wedge_indexes.first]
          reading = wedge_reading(atoms, centre, bond, neighbours)
          next unless reading.is_a?(Integer)

          record_hand!(atoms[centre], neighbours, reading, bond_order_sum(centre, bonds))
          bonds[wedge_indexes.first] = bond.merge(kind: :single)
        end
      end

      # The wedge bond indexes each atom carries as the narrow end, in
      # bond order.
      def wedges_by_centre(bonds)
        centres = Hash.new { |hash, key| hash[key] = [] }
        bonds.each_index do |index|
          bond = bonds[index]
          centres[bond[:from]] << index if %i[wedge hash].include?(bond[:kind])
        end
        centres
      end

      # The [FlatParity] reading of the centre's drawing: the wedge's
      # target lifts, every other ligand in the plane.
      def wedge_reading(atoms, centre, bond, neighbours)
        cx = atoms[centre].x2
        cy = atoms[centre].y2
        ligands = neighbours.map do |neighbour|
          [atoms[neighbour].x2 - cx, atoms[neighbour].y2 - cy]
        end
        lifts = neighbours.map do |neighbour|
          if neighbour == bond[:to]
            bond[:kind] == :wedge ? :up : :down
          else
            :plane
          end
        end
        FlatParity.parity(ligands, lifts)
      end

      # The reader's parity numbering in the model's marks: over four
      # drawn ligands TH1 reads odd; over three the other way round,
      # the reader inverting once for the hydrogen it appends — the
      # writer's own relation, so a recording reads back as written.
      def record_hand!(atom, neighbours, reading, valence_sum)
        four = neighbours.length == 4
        wanted = four ? 1 : 2
        atom.chirality = reading == wanted ? 'TH1' : 'TH2'
        atom.ligand_order = neighbours
        return if four || !atom.hydrogens.nil?

        # A three-ligand centre's fourth ligand is its implicit
        # hydrogen when the element's valence leaves room; a
        # lone-pair centre keeps none.
        count = Perception.implicit_hydrogens(atom, valence_sum)
        atom.hydrogens = count if count.is_a?(Integer) && count.positive?
      end

      # The centre's neighbours in the bond block's order.
      def bond_neighbours(centre, bonds)
        bonds.each_with_object([]) do |bond, acc|
          other = if bond[:from] == centre
                    bond[:to]
                  elsif bond[:to] == centre
                    bond[:from]
                  end
          acc << other if other && !acc.include?(other)
        end
      end

      def touches_aromatic?(index, bonds)
        bonds.any? do |bond|
          bond[:kind] == :aromatic && (bond[:from] == index || bond[:to] == index)
        end
      end

      def bond_order_sum(centre, bonds)
        bonds.sum do |bond|
          next 0 unless bond[:from] == centre || bond[:to] == centre

          Perception::BOND_ORDER.fetch(bond[:kind], 1)
        end
      end

      def atoms_count
        field(3, 0, 3).to_i
      end

      def adjacency_to_edges(adjacency)
        edges = []
        adjacency.each_with_index do |neighbors, index|
          neighbors.each { |to, kind| edges << Structure::Graph::Edge.new(from: index, to: to, kind: kind) if to > index }
        end
        edges
      end

      # The disconnected fragments of the atom block, each with its own
      # (atom, adjacency) sub-block: a breadth-first walk per unvisited
      # atom collects the fragment's atoms and the bonds inside it.
      def connected_fragments(atoms, adjacency)
        fragments = []
        visited = Array.new(atoms.length, false)
        atoms.each_index do |seed|
          next if visited[seed]

          fragment_atoms = []
          index_map = {}
          fragment_adjacency = Array.new(atoms.length) { {} }
          queue = [seed]
          visited[seed] = true
          until queue.empty?
            atom = queue.shift
            index_map[atom] = fragment_atoms.length
            fragment_atoms << atoms[atom]
            adjacency[atom].each do |to, _|
              next if visited[to]

              visited[to] = true
              queue << to
            end
          end
          fragment_order = index_map.keys
          fragment_adjacency = Array.new(fragment_atoms.length) { {} }
          fragment_order.each do |atom|
            adjacency[atom].each do |to, kind|
              fragment_adjacency[index_map[atom]][index_map[to]] = kind
            end
          end
          fragments << [fragment_atoms, fragment_adjacency]
        end
        fragments
      end
    end
  end
end

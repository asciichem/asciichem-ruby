# frozen_string_literal: true

module AsciiChem
  module Molfile
    # Model molecule → V2000 molfile. Authored x2/y2 coordinates are
    # used when present; otherwise a deterministic 2D layout is
    # computed (Layout walks atoms in the same order as
    # Structure::Graph, so positions map by index). Charges and
    # isotopes are emitted as `M  CHG` / `M  ISO` property lines.
    #
    # Tetrahedral chirality crosses through the stereo construction:
    # each marked centre's heavy ligands sit in a trigonal triangle
    # (90°/210°/330° in bond order) on a string-order axis, and a
    # wedge/dash on the first bond to a later atom realizes the hand
    # (TH1 → up, TH2 → down) — the chemomer synthesis's oracle-anchored
    # convention (chemomer#159: the flat first-bond rule on an
    # arbitrary layout mis-hands the molecule — the drawn bytes read
    # the enantiomer). A ligand another centre's triangle placed — or
    # a marked centre itself (ring-adjacent centres bond each other) —
    # is never moved; such a centre's wedge code XOR-compensates the
    # geometry deviation so the mark still realizes. Directional bonds
    # (`/`, `\`, E/Z) have no V2000 field: the model's Bond#direction
    # is documented as a molfile loss rather than silently invented
    # from geometry.
    class Writer
      BOND_TYPES = {
        single: 1, double: 2, triple: 3, aromatic: 4,
        wedge: 1, hash: 1
      }.freeze
      BOND_STEREO = { wedge: 1, hash: 6 }.freeze
      CHIRALITY_PARITY = { 'TH1' => 1, 'TH2' => 2 }.freeze

      def initialize(molecule, name: nil, layout: true)
        @molecule = molecule
        @name = name
      @layout = layout
      end

      def write
        @atoms, @edges = Structure::Graph.build!(@molecule)
        raise ParseError, "molecule has no bonds — a formula is not a structure" if @edges.empty? && @atoms.length > 1

        materialize_aromatic_hydrogens
        atoms = @atoms
        edges = @edges
        synthesize_stereo(atoms, edges) if @layout

        lines = []
        lines << @name.to_s
        lines << "  AsciiChem"
        lines << ""
        lines << format("%3d%3d  0  0  0  0  0  0  0  0999 V2000", atoms.length, edges.length)

        coords = atoms.each_index.map do |index|
          coordinates(atoms[index], index, atoms)
        end
        lay_out_ez(edges, coords)        # A non-finite coordinate is corrupt output by any standard
        # (the oracle declines it and engines disagree about it); the
        # writer refuses rather than emitting it.
        coords.each_with_index do |(x, y), index|
          unless x.finite? && y.finite?
            raise ParseError, "atom #{index + 1} laid out to non-finite coordinates"
          end
        end
        atoms.each_with_index do |atom, index|
          x, y = coords[index]
          lines << format("%10.4f%10.4f%10.4f %-3s 0  0%3d%3d  0  0  0  0  0  0  0  0  0",
                          x, y, atom.z2 || 0.0, atom.element,
                          CHIRALITY_PARITY.fetch(atom.chirality, 0),
                          hcount_code(atom))
        end

        wedges = wedge_bonds(atoms, edges)
        edges.each do |edge|
          type = BOND_TYPES.fetch(edge.kind) do
            raise ParseError, "#{edge.kind} bonds have no molfile V2000 type"
          end
          stereo = BOND_STEREO.fetch(edge.kind, 0)
          from, to = edge.from, edge.to
          if (wedge = wedges[edge.object_id])
            from, to, stereo = wedge
          end
          lines << format("%3d%3d%3d%3d  0  0  0  0  0  0  0",
                          from + 1, to + 1, type, stereo)
        end

        lines << property_line("M  CHG", charge_pairs(atoms))
        lines << property_line("M  ISO", isotope_pairs(atoms))
        lines << "M  END"
        lines.compact.join("\n") << "\n"
      end

      private

      # Directional bonds draw the E/Z layer: a direction rides a
      # single bond adjacent to a double bond, and the substituent's
      # SIDE of that double bond is the drawn information. The layout's
      # arbitrary placement carries no side semantics, so each
      # directional substituent is mirrored across the double-bond
      # axis until its side sign matches the drawn rule (the chemomer
      # synthesis's oracle-verified convention: `/` puts the
      # substituent opposite the axis direction in string order, `\`
      # puts it alongside). `C/C=C/C` draws trans, `C/C=C\C` cis.
      def lay_out_ez(edges, coords)
        edges.each do |edge|
          next unless edge.direction

          resolved = double_bond_axis(edges, edge)
          next unless resolved

          axis, p_index, u_index = resolved
          q_index = axis.from == p_index ? axis.to : axis.from

          # Place the substituent perpendicular to the double-bond
          # axis, on the drawn side, anchored at its bond partner. The
          # side reads against the STRING-ORDERED axis (a→b, the
          # chemomer lift's invariant — `/` draws the substituent
          # above when it follows the axis in string order, below when
          # it precedes; `\` mirrors), so `C/C=C/C` draws trans and
          # `C/C=C\C` cis regardless of which end the axis runs from.
          # The layout's own placement carries no side semantics
          # (elkrb draws chains collinear), so the stereobond's
          # neighbourhood is synthesized outright.
          a_index, b_index = [p_index, q_index].minmax
          ax, ay = coords[a_index]
          bx, by = coords[b_index]
          px, py = coords[p_index]
          dx, dy = bx - ax, by - ay
          length = Math.sqrt(dx * dx + dy * dy)
          # A degenerate axis (both endpoints at the origin — the
          # no-layout emission) carries no side to place against:
          # dividing by the zero length would write NaN coordinates
          # into the atom lines. Leave the substituent at its
          # coordinate-free position.
          next if length.zero?
          nx, ny = -dy / length, dx / length
          side = (edge.direction == :up ? 1 : -1) * (u_index > a_index ? 1 : -1)
          coords[u_index] = [px + nx * length * side, py + ny * length * side]
        end
      end

      # The double-bond axis a directional bond borders: which end of
      # the single bond touches a kind-2 bond's atom, with that
      # endpoint, the substituent (the other end), and the double-bond
      # edge whose other endpoint completes the axis.
      def double_bond_axis(edges, single)
        touches = lambda do |atom, other|
          edge = edges.find do |candidate|
            candidate.kind == :double &&
              ((candidate.from == atom && candidate.to != other) ||
               (candidate.to == atom && candidate.from != other))
          end
          edge ? [edge, atom, single.from == atom ? single.to : single.from] : nil
        end
        touches.call(single.from, single.to) || touches.call(single.to, single.from)
      end

      # The no-layout emission's wedge rule: one per chiral atom on
      # its first bond, TH1 up / TH2 down — the degenerate-coordinate
      # semantics the coordinate-free fixtures record (no stereo
      # derives from zeros).
      def flat_wedge_bonds(atoms, edges)
        wedges = {}
        atoms.each_with_index do |atom, index|
          next unless CHIRALITY_PARITY.key?(atom.chirality)

          edge = edges.find { |e| e.from == index || e.to == index }
          next unless edge

          stereo = atom.chirality == 'TH1' ? 1 : 6
          wedges[edge.object_id] =
            if edge.from == index
              [index, edge.to, stereo]
            else
              [index, edge.from, stereo]
            end
        end
        wedges
      end

      # One wedge per chiral atom through the stereo construction: the
      # wedge rides the centre's first bond to a LATER atom, oriented
      # centre → neighbour (the perception reads the code's first atom
      # as the centre), TH1 up / TH2 down — flipped when the drawn
      # triangle deviates from the canonical one (a reserved ligand
      # sits where another centre put it). Returns
      # { edge.object_id => [from, to, stereo] }.
      def wedge_bonds(atoms, edges)
        return flat_wedge_bonds(atoms, edges) if @synthesis_positions.nil?

        wedges = {}
        centers = atoms.each_index.select do |index|
          CHIRALITY_PARITY.key?(atoms[index].chirality)
        end
        centers.each do |index|
          bonds = edges.each_with_index.filter_map do |edge, edge_index|
            if edge.from == index
              [edge_index, edge.to]
            elsif edge.to == index
              [edge_index, edge.from]
            end
          end
          wedge = bonds.find { |_, neighbor| neighbor > index }
          next unless wedge

          wedge_index, = wedge
          neighbors = bonds.map { |_, neighbor| neighbor }
          # The wedge bond reads center-first (the perception reads the
          # code's first atom as the centre) — before the parity
          # evaluations, which assume it.
          kind = edges[wedge_index].kind
          edges[wedge_index] =
            if edges[wedge_index].from == index
              Structure::Graph::Edge.new(from: index, to: edges[wedge_index].to, kind: kind)
            else
              Structure::Graph::Edge.new(from: index, to: edges[wedge_index].from, kind: kind)
            end
          canonical = atom_parity(canonical_triangle(index, neighbors), edges, wedge_index,
                                  neighbors, 1)
          actual = atom_parity(@synthesis_positions, edges, wedge_index, neighbors, 1)
          deviates = !(canonical.nil? || actual.nil? || canonical == actual)
          # The marks are defined over the SMILES semantic ligand
          # order (Atom#ligand_order, set by the SMILES parser at
          # marked centres); the recipe's slots and the perception's
          # composition run in bond order. The reordering's parity
          # flips the hand the mark asks for exactly when a ring bond
          # closed late — fold it into the code with the geometric
          # deviation (the chemomer#159 ring-closure class).
          order_delta = order_delta_for(atoms[index], neighbors)
          flip = deviates ^ (order_delta == 1)
          fitted = atoms[index].chirality == 'TH1' ? 1 : 6
          stereo = if flip && fitted == 1
                     6
                   elsif flip
                     1
                   else
                     fitted
                   end
          wedges[edges[wedge_index].object_id] = [index, edges[wedge_index].to, stereo]
        end
        wedges
      end

      # The permutation parity between the centre's semantic ligand
      # order (Atom#ligand_order) and the bond order the construction
      # realizes; 0 when the model carries no semantic order (every
      # non-SMILES path — the identity convention) or the two orders
      # agree.
      def order_delta_for(atom, neighbors)
        semantic = atom.ligand_order
        return 0 unless semantic

        positions = neighbors.filter_map do |ligand|
          semantic.index(ligand)
        end
        return 0 if positions.length != neighbors.length || positions.uniq.length != neighbors.length

        inversions = 0
        positions.each_with_index do |value, i|
          positions[(i + 1)..].each do |later|
            inversions += 1 if value > later
          end
        end
        inversions % 2
      end

      # The canonical triangle's positions: every ligand at its angle
      # slot around the centre (the construction's no-reservation
      # geometry — the deviation's reference).
      def canonical_triangle(center, neighbors)
        scale = 60.0
        angles = [90.0, 210.0, 330.0].map { |a| a * Math::PI / 180.0 }
        cx = @synthesis_positions[center].first
        positions = @synthesis_positions.dup
        neighbors.take(3).each_with_index do |neighbor, slot|
          radians = angles[slot]
          positions[neighbor] = [cx + scale * Math.cos(radians), scale * Math.sin(radians)]
        end
        positions
      end

      # The 3D parity lift (the chemomer canonical/stereo atom_parity):
      # the heavy ligands lift to normalized 3D — the wedge bond's
      # target carries z = ± its drawn length — the implicit hydrogen
      # closes the tetrahedron at −(sum), and the bit is the triple
      # product's sign (negative = odd), inverted once because the H
      # was appended last. nil for degenerate geometry.
      def atom_parity(positions, edges, wedge_index, ligands, code)
        wedge = edges[wedge_index]
        cx, cy = positions[wedge.from]
        sign = code == 1 ? -1.0 : 1.0
        coord = ligands.take(3).map do |atom|
          x, y = positions[atom]
          dx, dy = x - cx, y - cy
          len = Math.sqrt(dx * dx + dy * dy)
          return nil if len < 1e-9

          z = atom == wedge.to ? sign * len : 0.0
          [dx / len, dy / len, z / len]
        end
        hydrogen = [0, 1, 2].map { |axis| -coord.sum { |v| v[axis] } }
        v1 = (0..2).map { |axis| coord[1][axis] - coord[0][axis] }
        v2 = (0..2).map { |axis| coord[2][axis] - coord[0][axis] }
        v3 = (0..2).map { |axis| hydrogen[axis] - coord[0][axis] }
        cross = [v1[1] * v2[2] - v1[2] * v2[1],
                 v1[2] * v2[0] - v1[0] * v2[2],
                 v1[0] * v2[1] - v1[1] * v2[0]]
        triple = cross.each_index.sum { |axis| cross[axis] * v3[axis] }
        return nil if triple.abs < 1e-12

        (triple < 0.0 ? 1 : 0) ^ 1
      end

      # MDL H-count code: 0 default, 1 H0, 2 H1, 3 H2, ... — so a
      # stated count n crosses as n + 1.
      def hcount_code(atom)
        atom.hydrogens.nil? ? 0 : atom.hydrogens + 1
      end

      # The H atom records materialized for aromatic carriers (see
      # materialize_aromatic_hydrogens); the writer's atom-line and
      # property-pair reads need only these fields.
      HydrogenAtom = Struct.new(:element, :z2, :chirality, :hydrogens,
                                :charge, :isotope, keyword_init: true)

      # Aromatic carriers lose their bracket H in the identity pipe:
      # the V2000 H-count column is oracle-ignored (the release engine
      # never reads it — the hcount-ignored oracle recording), and the
      # valence derivation does not hand aromatic atoms their H (Hückel
      # perception reads aromatic N as pyridine-type by default), so a
      # pyrrole's [nH] reads one hydrogen short (asciichem-ruby#181).
      # The explicit H atom is the one transport that survives — the
      # same posture as [2H], which is a real atom. Non-aromatic
      # carriers are untouched: their H derive by valence everywhere,
      # and materializing those would churn the recorded corpus
      # molfiles (the alanine stereocenters) whose bytes the fixtures
      # pin.
      def materialize_aromatic_hydrogens
        @h_carriers = {}
        extra_atoms = []
        extra_edges = []
        @atoms.each_with_index do |atom, index|
          next unless atom.aromatic && atom.hydrogens.to_i.positive?

          atom.hydrogens.times do |nth|
            target = @atoms.length + extra_atoms.length
            @h_carriers[target] = [index, nth]
            extra_atoms << HydrogenAtom.new(element: 'H', z2: nil,
                                            chirality: nil, hydrogens: nil)
            extra_edges << Structure::Graph::Edge.new(from: index, to: target,
                                                      kind: :single)
          end
        end
        @atoms += extra_atoms
        @edges += extra_edges
      end

      # Authored coordinates win; otherwise positions from the
      # deterministic 2D layout (same walk order as the graph).
      # Materialized H atoms sit offset from their carrier (stacked
      # when several), since no layout position exists for them.
      def coordinates(atom, index, _atoms)
        if (carrier = @h_carriers[index])
          x, y = coordinates(@atoms[carrier[0]], carrier[0], _atoms)
          return [x + 0.75, y + 0.75 * carrier[1]]
        end

        return @synthesis_positions[index] if @synthesis_positions

        return [0.0, 0.0] unless @layout

        @layout_positions ||= AsciiChem::Layout.layout(@molecule).atoms
        placed = @layout_positions[index]
        placed ? [placed.x, placed.y] : [0.0, 0.0]
      end

      # The stereo construction's positions when any atom carries
      # chirality: the string-order axis (the chemomer synthesis's
      # base), the marked centres' ligand triangles layered on. nil
      # when the molecule is achiral — the elkrb layout stands.
      def synthesize_stereo(atoms, edges)
        centers = atoms.each_index.select do |index|
          CHIRALITY_PARITY.key?(atoms[index].chirality)
        end
        return if centers.empty?

        scale = 60.0
        positions = atoms.each_index.map { |index| [index * scale, 0.0] }
        angles = [90.0, 210.0, 330.0].map { |a| a * Math::PI / 180.0 }
        placed = {}
        centers.each do |center|
          neighbors = edges.filter_map do |edge|
            edge.from == center ? edge.to : (edge.to == center ? edge.from : nil)
          end
          next if neighbors.length < 2

          neighbors.take(3).each_with_index do |neighbor, slot|
            next if centers.include?(neighbor) || placed.key?(neighbor)

            radians = angles[slot]
            positions[neighbor] = [positions[center].first + scale * Math.cos(radians),
                                   scale * Math.sin(radians)]
            placed[neighbor] = true
          end
        end
        @synthesis_positions = positions
      end

      def charge_pairs(atoms)
        atoms.each_with_index
             .filter_map { |atom, i| [i + 1, charge_value(atom.charge)] if atom.charge }
      end

      def isotope_pairs(atoms)
        atoms.each_with_index
             .filter_map { |atom, i| [i + 1, atom.isotope.to_i] if atom.isotope }
      end

      # The model's number-then-sign charge ("2+") → signed integer.
      def charge_value(charge)
        count = charge[/\A\d+/]&.to_i || 1
        charge.end_with?("-") ? -count : count
      end

      def property_line(prefix, pairs)
        return nil if pairs.empty?

        pairs.reduce(+"#{prefix}%3d" % pairs.length) do |line, (idx, value)|
          line << format("%4d%4d", idx, value)
        end
      end
    end
  end
end

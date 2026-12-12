# frozen_string_literal: true

module AsciiChem
  module Molfile
    # Model molecule → V2000 molfile. Authored x2/y2 coordinates are
    # used when present; otherwise a deterministic 2D layout is
    # computed (Layout walks atoms in the same order as
    # Structure::Graph, so positions map by index). Charges and
    # isotopes are emitted as `M  CHG` / `M  ISO` property lines; a
    # stated hydrogen count rides the valence column (the total
    # valence), the one hydrogen carrier every reader honours — the
    # query-only hydrogen-count column turns the atom into a query in
    # RDKit, and the reference skips it. The atom stereo-parity column
    # stays at zero: the hand is the wedge's.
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
      # The crossed double bond (V2000 stereo 3, "either"): an UNMARKED
      # stereogenic double bond must not carry a drawn side — the
      # SMILES said nothing about it, the record's identifier has no
      # /b, and a real-angle drawing (the elkrb base, a branch off the
      # string-order axis) would DEFINE the bond and the oracle would
      # read a phantom /b. The code states the undefined-ness the
      # CTfile way.
      CROSS_BOND = 3
      CHIRALITY_MARKS = %w[TH1 TH2].freeze
      # The property block's entries ride eight to a line, the format's
      # limit: the reference InChI reads none of a longer isotope line.
      PROPERTY_ENTRIES = 8

      def initialize(molecule, name: nil, layout: true)
        @molecule = molecule
        @name = name
      @layout = layout
      end

      def write
        @atoms, @edges = pooled_structure
        unless @pooled_components
          raise ParseError, "molecule has no bonds — a formula is not a structure" if @edges.empty? && @atoms.length > 1
        end

        materialize_aromatic_hydrogens
        atoms = @atoms
        edges = @edges
        synthesize_stereo(atoms, edges) if @layout

        coords = atoms.each_index.map do |index|
          coordinates(atoms[index], index, atoms)
        end
        lay_out_ez(edges, coords)
        # The wedges read the final geometry: the E/Z layout may move a
        # centre or a ligand after the stereo construction placed it,
        # and the repair the wedge assignment runs may move ligands
        # again — the atom lines are written after both.
        @synthesis_positions = coords if @synthesis_positions
        wedges = assign_wedges(atoms, edges)
        crossed = crossed_double_bonds(edges)
        coords = @synthesis_positions if @synthesis_positions

        lines = []
        lines << @name.to_s
        lines << "  AsciiChem"
        lines << ""
        lines << format("%3d%3d  0  0  0  0  0  0  0  0999 V2000", atoms.length, edges.length)
        # A non-finite coordinate is corrupt output by any standard
        # (the oracle declines it and engines disagree about it); the
        # writer refuses rather than emitting it.
        coords.each_with_index do |(x, y), index|
          unless x.finite? && y.finite?
            raise ParseError, "atom #{index + 1} laid out to non-finite coordinates"
          end
        end
        atoms.each_with_index do |atom, index|
          x, y = coords[index]
          lines << format("%10.4f%10.4f%10.4f %-3s 0  0  0  0  0%3d  0  0  0  0  0  0  0",
                          x, y, atom.z2 || 0.0, atom.element, valence_code(atom, index))
        end

        edges.each do |edge|
          type = BOND_TYPES.fetch(edge.kind) do
            raise ParseError, "#{edge.kind} bonds have no molfile V2000 type"
          end
          stereo = BOND_STEREO.fetch(edge.kind, 0)
          from, to = edge.from, edge.to
          if (wedge = wedges[edge.object_id])
            from, to, stereo = wedge
          end
          stereo = CROSS_BOND if edge.kind == :double && crossed.include?(edge.object_id)
          lines << format("%3d%3d%3d%3d  0  0  0  0  0  0  0",
                          from + 1, to + 1, type, stereo)
        end

        lines.concat(property_lines("M  CHG", charge_pairs(atoms)))
        lines.concat(property_lines("M  ISO", isotope_pairs(atoms)))
        lines << "M  END"
        lines.compact.join("\n") << "\n"
      end

      private

      # The atoms and edges the file carries: a single molecule's own,
      # or a formula's dot components pooled into one block with index
      # offsets — the V2000 way to carry disconnected components in one
      # file (the reference InChI reads the fragments as the formula's
      # components).
      def pooled_structure
        nodes = if @molecule.is_a?(Model::Formula)
                  @molecule.nodes
                else
                  [@molecule]
                end
        @pooled_components = nodes.length > 1
        atoms = []
        edges = []
        # Each atom's component offset: the SMILES parser numbers
        # `Atom#ligand_order` within its own molecule, while the pooled
        # neighbors speak global indices — the delta lookup translates
        # through this map, or every component after the first silently
        # loses its ring-closure reordering parity (the multi-component
        # macrolide mirrors).
        @ligand_offsets = []
        nodes.each do |node|
          # A bare Atom node (the model allows a formula over loose
          # atoms) wraps into the container Graph.build! walks.
          container = node.is_a?(Model::Atom) ? Model::Formula.new(nodes: [node]) : node
          component_atoms, component_edges = Structure::Graph.build!(container)
          raise ParseError, "molecule has no bonds — a formula is not a structure" if component_edges.empty? && component_atoms.length > 1

          offset = atoms.length
          atoms.concat(component_atoms)
          component_atoms.each { @ligand_offsets << offset }
          component_edges.each do |edge|
            edges << Structure::Graph::Edge.new(from: edge.from + offset,
                                                to: edge.to + offset,
                                                kind: edge.kind,
                                                direction: edge.direction)
          end
        end
        [atoms, edges]
      end

      # The unmarked double bonds, as edge object ids: a double bond
      # none of whose adjacent single bonds carries a direction mark.
      # A mark defines the bond's drawn side (the E/Z layer places the
      # substituent); without one the bond is UNDEFINED and the
      # crossed code states it — geometry never defines an unmarked
      # bond, whatever base the drawing used. The code is redundant
      # on a bond with no side to specify (a carbonyl) and harmless
      # there: the reference ignores "either" on a non-stereogenic
      # bond, and every recorded tranche reproduces with the crossings
      # in place (the 6,364 rows of breadth10/11 among them).
      def crossed_double_bonds(edges)
        marked_atoms = edges.select { |edge| edge.kind != :double && edge.direction }
                            .flat_map { |edge| [edge.from, edge.to] }
        edges.each_with_object([]) do |edge, crossed|
          next unless edge.kind == :double
          next if marked_atoms.include?(edge.from) || marked_atoms.include?(edge.to)

          crossed << edge.object_id
        end
      end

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
          # The substituent's side of the axis is drawn information: the
          # stereo repair moves neither the substituent nor the axis it
          # reads against.
          @pinned ||= {}
          @pinned[u_index] = true
          @pinned[p_index] = true
          @pinned[q_index] = true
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
      # its first single bond, TH1 up / TH2 down — the
      # degenerate-coordinate semantics the coordinate-free fixtures
      # record (no stereo derives from zeros).
      def flat_wedge_bonds(atoms, edges)
        wedges = {}
        atoms.each_with_index do |atom, index|
          next unless CHIRALITY_MARKS.include?(atom.chirality)

          edge = edges.find do |e|
            e.kind == :single && (e.from == index || e.to == index)
          end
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

      # The wedges over the stereo construction: assigned centre by
      # centre, the layout repaired where a centre cannot read, until
      # every centre carries a wedge or no repair is left. Returns
      # { edge.object_id => [from, to, stereo] }.
      def assign_wedges(atoms, edges)
        return wedge_bonds(atoms, edges) if @synthesis_positions.nil?

        wedges = nil
        12.times do
          wedges = wedge_bonds(atoms, edges)
          break if @unreadable.empty?

          owner = @synthesis_owner
          centers = atoms.each_index.select do |index|
            CHIRALITY_MARKS.include?(atoms[index].chirality)
          end
          repaired = @unreadable.count do |center|
            !turn_reserved_apart(@synthesis_positions, neighbors_of(edges, center), centers, owner, center)
          end
          break if repaired.zero?
        end
        wedges
      end

      def neighbors_of(edges, center)
        edges.filter_map do |edge|
          edge.from == center ? edge.to : (edge.to == center ? edge.from : nil)
        end
      end

      # One wedge per chiral atom through the stereo construction: the
      # wedge rides one of the centre's bonds, oriented centre →
      # neighbour (the perception reads the code's first atom as the
      # centre). The writer reads its own drawing the way the perception
      # will ([`FlatParity`]): the wedge is the first LATER neighbour
      # whose drawing defines a parity, and the code is up when that
      # reading is the parity the mark asks for, down otherwise. A bond
      # carries one wedge: a centre whose every readable bond another
      # centre already claimed, or whose drawing defines no parity, is
      # left for the repair ([`assign_wedges`]). Returns
      # { edge.object_id => [from, to, stereo] }.
      def wedge_bonds(atoms, edges)
        return flat_wedge_bonds(atoms, edges) if @synthesis_positions.nil?

        wedges = {}
        claimed = {}
        @unreadable = []
        centers = atoms.each_index.select do |index|
          CHIRALITY_MARKS.include?(atoms[index].chirality)
        end
        centers.each do |index|
          bonds = edges.each_with_index.filter_map do |edge, edge_index|
            if edge.from == index
              [edge_index, edge.to]
            elsif edge.to == index
              [edge_index, edge.from]
            end
          end
          neighbors = bonds.map { |_, neighbor| neighbor }
          # A wedge rides a single bond: no reader accepts one on a
          # multiple bond (a hypervalent centre's oxo ligand; SP3
          # centres never face the case).
          wedgable = bonds.select { |edge_index, _| edges[edge_index].kind == :single }
          candidates = wedge_candidates(index, wedgable, neighbors).reject { |wedge_index, _| claimed[wedge_index] }
          next if candidates.empty?

          fitted = atoms[index].chirality == 'TH1' ? 1 : 6
          chosen = nil
          if [3, 4].include?(neighbors.length)
            # The parity value the mark asks for, in the reader's own
            # numbering: over four drawn ligands TH1 reads odd and TH2
            # even — the ordered ligands' handedness — and over three
            # the other way round, the reader inverting once for the
            # hydrogen it appends. The marks are defined over the SMILES
            # semantic ligand order (Atom#ligand_order, set by the SMILES
            # parser at marked centres) while the reader walks the bond
            # order; the reordering's parity flips the value exactly when
            # a ring bond closed late (the chemomer#159 ring-closure
            # class).
            four = neighbors.length == 4
            required = if fitted == 1
                         four ? 1 : 2
                       else
                         four ? 2 : 1
                       end
            offset = @ligand_offsets ? @ligand_offsets[index] : 0
            required = 3 - required if order_delta_for(atoms[index], neighbors, offset) == 1
            candidates.each do |wedge_index, target|
              # Two ligands on one ray leave the reading to the reader's
              # tie order — no candidate of such a drawing is trusted,
              # the repair turns the reserved ones apart instead.
              next unless ligands_apart?(@synthesis_positions, index, neighbors)

              reading = flat_reading(@synthesis_positions, index, neighbors, target)
              next unless reading.is_a?(Integer)

              chosen = [wedge_index, reading == required ? 1 : 6]
              break
            end
          end
          unless chosen
            # No readable bond: the fitted code on the first free one —
            # the perception records the centre undefined until a repair
            # makes it read.
            @unreadable << index
            chosen = [candidates.first.first, fitted]
          end
          wedge_index, stereo = chosen
          claimed[wedge_index] = true
          # The wedge bond reads center-first (the perception reads the
          # code's first atom as the centre).
          kind = edges[wedge_index].kind
          target = edges[wedge_index].from == index ? edges[wedge_index].to : edges[wedge_index].from
          edges[wedge_index] = Structure::Graph::Edge.new(from: index, to: target, kind: kind)
          wedges[edges[wedge_index].object_id] = [index, target, stereo]
        end
        wedges
      end

      # The centre's bonds that may carry the wedge, `(edge index,
      # neighbour)`: the later neighbours in bond order first, then the
      # earlier ones; at a four-ligand centre the wedge prefers the
      # first three in neighbour order.
      def wedge_candidates(index, bonds, neighbors)
        later = bonds.select { |_, neighbor| neighbor > index }
        earlier = bonds.select { |_, neighbor| neighbor < index }
        if neighbors.length >= 4
          later = later.sort_by { |_, neighbor| neighbors.index(neighbor) < 3 ? 0 : 1 }
        end
        later + earlier
      end

      # Whether every pair of the centre's ligand directions is its own
      # ray: two ligands drawn on one direction leave the reading to the
      # reader's tie order. The reader's own gates refuse the genuinely
      # ambiguous spreads; this only refuses the exact tie.
      def ligands_apart?(positions, center, neighbors)
        cx, cy = positions[center]
        radians = neighbors.map do |neighbor|
          Math.atan2(positions[neighbor][1] - cy, positions[neighbor][0] - cx)
        end
        radians.each_with_index.all? do |one, i|
          radians[(i + 1)..].all? do |other|
            delta = (one - other).abs % (2.0 * Math::PI)
            [delta, (2.0 * Math::PI) - delta].min > 2.0 * Math::PI / 180.0
          end
        end
      end

      # The perception's reading of the centre over `positions` with a
      # wedge on the bond to `target` ([`FlatParity`]): the parity value,
      # or the undefined/unknown verdict.
      def flat_reading(positions, center, neighbors, target)
        cx, cy = positions[center]
        ligands = neighbors.map do |neighbor|
          [positions[neighbor][0] - cx, positions[neighbor][1] - cy]
        end
        lifts = neighbors.map { |neighbor| neighbor == target ? :up : :plane }
        FlatParity.parity(ligands, lifts)
      end

      # The permutation parity between the centre's semantic ligand
      # order (Atom#ligand_order) and the bond order the construction
      # realizes; 0 when the model carries no semantic order (every
      # non-SMILES path — the identity convention) or the two orders
      # agree. The semantic order is component-local: the lookup
      # translates through the atom's pooled offset.
      def order_delta_for(atom, neighbors, offset = 0)
        semantic = atom.ligand_order
        return 0 unless semantic

        positions = neighbors.filter_map do |ligand|
          semantic.index(ligand - offset)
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

      # The valence column: the total valence (bond order sum plus the
      # stated hydrogens) of an atom whose hydrogen count the model
      # states — the one hydrogen carrier every reader honours. An
      # aromatic carrier states nothing here: its hydrogens are
      # explicit atoms (materialize_aromatic_hydrogens) and the
      # aromatic bond order is the reader's to assign.
      def valence_code(atom, index)
        return 0 if atom.aromatic || !atom.hydrogens.is_a?(Integer)

        total = Perception.bond_order_sum(index, @edges) + atom.hydrogens
        return 0 if total > MAX_VALENCE

        total.zero? ? ZERO_VALENCE : total
      end

      # The H atom records materialized for aromatic carriers (see
      # materialize_aromatic_hydrogens); the writer's atom-line and
      # property-pair reads need only these fields.
      HydrogenAtom = Struct.new(:element, :z2, :chirality, :hydrogens,
                                :charge, :isotope, :aromatic, keyword_init: true)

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
      # The elkrb backend's coordinates over the original atoms, per
      # component for a pooled formula (cascading left to right);
      # padded to the augmented atom count (the materialized
      # hydrogens take the carrier branch and never index it).
      def elkrb_stereo_positions
        nodes = @molecule.is_a?(Model::Formula) ? @molecule.nodes.grep(Model::Molecule) : [@molecule]
        positions = []
        offset_x = 0.0
        nodes.each do |molecule|
          laid = AsciiChem::Layout.layout(molecule).atoms
          next if laid.empty?

          positions.concat(laid.map { |atom| [atom.x + offset_x, atom.y] })
          offset_x += laid.map(&:x).max + 1.5
        end
        positions.concat(Array.new(@atoms.length - positions.length, [0.0, 0.0])) if positions.length < @atoms.length
        positions
      end

      # Each dot component lays out on its own canvas and the
      # components cascade left to right a bond length apart (the
      # elkrb backend is per-molecule; the pooled atoms share one
      # file).
      def pooled_layout_positions
        placed = Struct.new(:x, :y)
        result = []
        offset_x = 0.0
        @molecule.nodes.grep(Model::Molecule).each do |molecule|
          laid = AsciiChem::Layout.layout(molecule).atoms
          next if laid.empty?

          result.concat(laid.map { |atom| placed.new(atom.x + offset_x, atom.y) })
          offset_x += laid.map(&:x).max + 1.5
        end
        result
      end

      def coordinates(atom, index, _atoms)
        if (carrier = @h_carriers[index])
          x, y = coordinates(@atoms[carrier[0]], carrier[0], _atoms)
          return [x + 0.75, y + 0.75 * carrier[1]]
        end

        return @synthesis_positions[index] if @synthesis_positions

        return [0.0, 0.0] unless @layout

        @layout_positions ||= if @pooled_components
                                pooled_layout_positions
                              else
                                AsciiChem::Layout.layout(@molecule).atoms
                              end
        placed = @layout_positions[index]
        placed ? [placed.x, placed.y] : [0.0, 0.0]
      end

      # The stereo construction's positions when any atom carries
      # chirality: the string-order axis (the chemomer synthesis's
      # base), the marked centres' ligand triangles layered on. nil
      # when the molecule is achiral — the elkrb layout stands.
      def synthesize_stereo(atoms, edges)
        synthesize_axis_stereo(atoms, edges)
        return unless @layout == :elkrb

        # The elkrb base: the wedge reader reads over the backend's
        # own coordinates (the breadth17 recordings). The axis
        # synthesis above still built the ligand ownership the repair
        # consults — it placed nothing into the positions now.
        @synthesis_positions = elkrb_stereo_positions
      end

      # The string-order stereo construction: the axis positions, the
      # marked centres' ligand triangles, and the ligand ownership the
      # repair consults.
      def synthesize_axis_stereo(atoms, edges)
        centers = atoms.each_index.select do |index|
          CHIRALITY_MARKS.include?(atoms[index].chirality)
        end
        return if centers.empty?

        scale = 60.0
        positions = atoms.each_index.map { |index| [index * scale, 0.0] }
        angles = [90.0, 210.0, 330.0].map { |a| a * Math::PI / 180.0 }
        # A centre with four heavy ligands has no hydrogen behind the
        # plane: its fourth ligand needs a drawn slot of its own, or
        # two ligands share the string-order axis and the drawing is
        # ambiguous. The slots then go to the movable ligands in
        # turn — none is spent on a reserved one.
        four_angles = angles + [270.0 * Math::PI / 180.0]
        placed = {}
        owner = {}
        @synthesis_owner = owner
        centers.each do |center|
          neighbors = edges.filter_map do |edge|
            edge.from == center ? edge.to : (edge.to == center ? edge.from : nil)
          end
          next if neighbors.length < 2

          movable = neighbors.reject { |neighbor| centers.include?(neighbor) || placed.key?(neighbor) }
          slots = if neighbors.length >= 4
                    movable.take(4).each_with_index.map { |neighbor, slot| [neighbor, four_angles[slot]] }
                  else
                    neighbors.take(3).each_with_index.filter_map do |neighbor, slot|
                      [neighbor, angles[slot]] unless centers.include?(neighbor) || placed.key?(neighbor)
                    end
                  end
          slots.each do |neighbor, radians|
            positions[neighbor] = [positions[center].first + scale * Math.cos(radians),
                                   scale * Math.sin(radians)]
            placed[neighbor] = true
            owner[neighbor] = center
          end
        end
        @synthesis_positions = positions
      end

      # A centre that cannot read has two ligands on one ray, or two in
      # a straight line: the construction leaves a reserved ligand —
      # another centre, or a ligand an earlier centre placed — on the
      # string-order axis beside its own chain neighbours.
      # Turns one reserved ligand of the unreadable `center` into the
      # widest gap between its other ligands, or draws a far one at the
      # centre's bond length; false when it did, true when no reserved
      # ligand sits on a crowded ray, a straight line, or a bond too long
      # to read.
      # The widest angular gap between a centre's ligand rays.
      def largest_gap(radians, neighbors)
        sorted = neighbors.map { |neighbor| radians[neighbor] }.sort
        gaps = sorted.each_with_index.map do |angle, index|
          after = sorted[(index + 1) % sorted.length]
          after += 2.0 * Math::PI if index + 1 == sorted.length
          after - angle
        end
        gaps.max || 0.0
      end

      def widest_gap_placement(neighbors, victim, radians, distance)
        others = neighbors.reject { |neighbor| neighbor == victim }
                          .sort_by { |neighbor| radians[neighbor] }
        gaps = others.each_with_index.map do |neighbor, slot|
          after = radians[others[(slot + 1) % others.length]]
          after += 2.0 * Math::PI if slot + 1 == others.length
          [after - radians[neighbor], radians[neighbor]]
        end
        gap, start = gaps.max_by(&:first)
        [start + (gap / 2.0), distance.call(victim)]
      end

      def turn_reserved_apart(positions, neighbors, centers, owner, center)
        cx, cy = positions[center]
        radians = neighbors.to_h do |neighbor|
          [neighbor, Math.atan2(positions[neighbor][1] - cy, positions[neighbor][0] - cx)]
        end
        separation = lambda do |one, other|
          delta = (radians[one] - radians[other]).abs % (2.0 * Math::PI)
          [delta, 2.0 * Math::PI - delta].min
        end
        reserved = neighbors.select do |neighbor|
          (centers.include?(neighbor) || owner.key?(neighbor)) && !@pinned&.key?(neighbor)
        end
        crowded, straight = reserved.partition do |neighbor|
          neighbors.any? do |other|
            other != neighbor && separation.call(neighbor, other) < 25.0 * Math::PI / 180.0
          end
        end
        candidates = (crowded + straight.select do |neighbor|
          neighbors.any? do |other|
            other != neighbor && (separation.call(neighbor, other) - Math::PI).abs < 15.0 * Math::PI / 180.0
          end
        end).sort.reverse
        distance = lambda do |neighbor|
          Math.hypot(positions[neighbor][0] - cx, positions[neighbor][1] - cy)
        end
        victim = nil
        angle = nil
        reach = nil
        candidates.each do |candidate|
          cand_angle, cand_reach = widest_gap_placement(neighbors, candidate, radians, distance)
          dx = cx + (cand_reach * Math.cos(cand_angle)) - positions[candidate][0]
          dy = cy + (cand_reach * Math.sin(cand_angle)) - positions[candidate][1]
          next if Math.hypot(dx, dy) < 1.0e-3

          victim = candidate
          angle = cand_angle
          reach = cand_reach
          break
        end
        unless victim
          # A bond far longer than the centre's others fails the reader's
          # length-ratio gate (a ring closed across the string-order
          # axis): the far reserved ligand is drawn at the centre's own
          # bond length, in the direction it already points. Checked
          # before the bunched-arc rescue so a 40x bond is pulled in
          # rather than swung at its full span.
          far = reserved.max_by { |neighbor| distance.call(neighbor) }
          min_reach = neighbors.map { |neighbor| distance.call(neighbor) }.min
          if far && distance.call(far) >= 30.0 * min_reach
            victim = far
            reach = min_reach
            angle = radians[victim]
          elsif neighbors.length == 3 && reserved.any? && largest_gap(radians, neighbors) > 200.0 * Math::PI / 180.0
            # The bunched-arc rescue: every ligand inside a narrow arc
            # (the largest gap beyond 200°) reads flat — the parity lift
            # sees the implicit hydrogen's slot and nothing to lean
            # against, and the centre lands undefined whatever the wedge
            # says (the steroid crowding: three ring-fused ligands in a
            # 70° fan). Any reserved ligand moves into the widest gap,
            # spreading the fan; its own centre rides the rigid cascade.
            victim = reserved.max
            angle, reach = widest_gap_placement(neighbors, victim, radians, distance)
          else
            return true
          end
        end
        target = [cx + reach * Math.cos(angle), cy + reach * Math.sin(angle)]
        step = [target[0] - positions[victim][0], target[1] - positions[victim][1]]
        positions[victim] = target
        owner.each do |ligand, placer|
          next unless placer == victim
          next if @pinned&.key?(ligand)

          positions[ligand] = [positions[ligand][0] + step[0], positions[ligand][1] + step[1]]
        end
        false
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

      def property_lines(prefix, pairs)
        pairs.each_slice(PROPERTY_ENTRIES).map do |slice|
          slice.reduce(+"#{prefix}%3d" % slice.length) do |line, (idx, value)|
            line << format("%4d%4d", idx, value)
          end
        end
      end
    end
  end
end

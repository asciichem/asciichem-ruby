# frozen_string_literal: true

module AsciiChem
  module Smiles
    # Model molecule → deterministic SMILES.
    #
    # Deterministic rules (not a canonical-rank algorithm):
    # - DFS from the first atom.
    # - At each atom: ring-closure digits first, then branches
    #   (sorted), then the continuation chain.
    # - The continuation child is chosen by: single/aromatic bond
    #   first (multiple bonds become branches, the way chemists write
    #   SMILES), then the largest unvisited subtree, then the lowest
    #   index.
    # - Ring digits are assigned in encounter order (1..9).
    #
    # The stability property `write(parse(write(x))) == write(x)` and
    # structural round-tripping are spec'd. Wedge/hash/dative/wavy
    # bonds and formula-only molecules raise.
    class Writer
      LOWERCASE_AROMATIC = %w[C N O S P B Se As].freeze
      ORGANIC = %w[B C N O P S F Cl Br I].freeze
      BOND_TOKENS = {
        single: '-', double: '=', triple: '#', quadruple: '$', aromatic: ':'
      }.freeze
      CONTINUATION_BONDS = %i[single aromatic].freeze

      # Aromatic lowercase heteroatoms with an implicit hydrogen need
      # brackets: bare `n`/`o`/`s` imply none.
      HETERO_IMPLICIT_H = %w[N O S P Se As].freeze

      def initialize(molecule)
        @molecule = molecule
      end

      def write
        atoms, edges = Structure::Graph.build!(@molecule)
        # A single-atom component is valid SMILES (water "O", ions);
        # multiple atoms with no bonds is a formula, not a structure.
        raise ParseError, 'molecule has no bonds — a formula is not a structure' if edges.empty? && atoms.length > 1

        @atoms = atoms
        perceive_aromaticity(atoms, edges)
        build_adjacency(edges)
        @visited = {}
        @digits = Array.new(atoms.length) { [] }
        @digit_by_edge = {}
        @next_digit = 1
        # Emission builds ordered units (atoms, literals); ring digits
        # attach to per-atom lists so both endpoints carry them
        # without string surgery.
        @units = []
        @tree_children = Array.new(atoms.length) { [] }
        @closures = Array.new(atoms.length) { [] }
        @tree_size = Array.new(atoms.length, 1)

        build_tree(0, nil)
        compute_tree_size(0)
        compute_written_orders
        emit(0, nil, nil)

        @units.map do |unit|
          if unit.first == :atom
            index = unit.last
            atom_token(index) + @digits[index].join
          else
            unit.last
          end
        end.join
      end

      private

      # The canonicalizer consumes the perception pass (TODO.v2/13
      # item 2): atoms in perceived aromatic rings are written as
      # aromatic (lowercase) and the ring bonds between them carry no
      # bond symbol — Kekulé benzene canonicalizes to `c1ccccc1`, so
      # both spellings converge. Perception's Hückel counting keeps
      # quinone-like rings out.
      #
      # Hydrogens are inferred for lowercase carbon but NOT for
      # heteroatoms: pyrrole's N must be written `[nH]` or the SMILES
      # states a pyridine-type nitrogen instead. The perceived
      # implicit count for ring atoms is recorded for that decision.
      def perceive_aromaticity(atoms, edges)
        @perceived_aromatic = {}
        @perceived_ring_edges = {}
        @perceived_hydrogens = {}
        AsciiChem::Perception.aromatic_rings(atoms, edges).each do |ring|
          ring.each do |index|
            @perceived_aromatic[index] = true
            next if atoms[index].aromatic == true

            @perceived_hydrogens[index] = AsciiChem::Perception.implicit_hydrogens(
              atoms[index],
              AsciiChem::Perception.hydrogen_valence_sum(index, edges, ring, atoms)
            )
          end
          ring.each_with_index do |atom, i|
            other = ring[(i + 1) % ring.length]
            @perceived_ring_edges[[atom, other].minmax] = true
          end
        end
      end

      # Hydrogens the written token must state: the source's own count
      # wins; otherwise only a ring PERCEIVED from Kekulé bond orders
      # gets perception's implicit count. Source-aromatic heteroatoms
      # need no stated H in the token: the donation-donor rule
      # (perception.rb) re-derives the count deterministically on the
      # next read — pyrrole round-trips as `c1ccnc1` and still
      # perceives its N hydrogen.
      def writing_hydrogens(index)
        stated = @atoms[index].hydrogens
        return stated unless stated.nil?

        @perceived_hydrogens[index]
      end

      # Aromatic for WRITING: the source flagged the atom, or
      # perception found it in an aromatic ring.
      def aromatic?(index)
        @atoms[index].aromatic == true || @perceived_aromatic.key?(index)
      end

      def perceived_ring_bond?(from, to)
        @perceived_ring_edges.key?([from, to].minmax) &&
          aromatic?(from) && aromatic?(to)
      end

      def build_adjacency(edges)
        @adjacency = Array.new(@atoms.length) { {} }
        @directions = {}
        @model_neighbours = Array.new(@atoms.length) { [] }
        edges.each do |edge|
          key = [edge.from, edge.to]
          @adjacency[edge.from][edge.to] = edge.kind
          @adjacency[edge.to][edge.from] = edge.kind
          key = key.minmax
          @directions[key] = edge.direction if edge.direction
          # The edge array is in model node order: each atom's
          # reference neighbours, for SMILES parity bookkeeping.
          @model_neighbours[edge.from] << edge.to
          @model_neighbours[edge.to] << edge.from
        end
      end

      # The order neighbours are WRITTEN in: parent first, then ring
      # closures, then branches (rank order), then the continuation.
      # Tetrahedral parity flips with odd permutations of this order
      # against the model's reference order, so the emitted @/@@ is
      # corrected per atom. Ring-closure neighbours in the reference
      # order are slice-3 scope (acyclic stereo is corrected here).
      def compute_written_orders
        @written_order = Array.new(@atoms.length)
        walk = lambda do |index, parent|
          order = parent ? [parent] : []
          order += @closures[index].dup
          # Appearance order: branches (rank order), then the
          # continuation — emit() writes them that way.
          ordered = @tree_children[index].sort_by { |child| continuation_rank(index, child) }
          order += ordered[1..] + [ordered.first] unless ordered.empty?
          @written_order[index] = order
          @tree_children[index].each { |child| walk.call(child, index) }
        end
        walk.call(0, nil)
      end

      # TH1 -> TH2 flip when the written order is an odd permutation
      # of the model's reference order (implicit hydrogens sort first
      # on both sides). The reference order is the chirality marks'
      # own: Atom#ligand_order (the SMILES semantic order) when the
      # parser recorded it, the model's creation order otherwise.
      def chirality_token(index)
        chirality = @atoms[index].chirality
        return '' unless chirality

        reference = ([:h] if @atoms[index].hydrogens.to_i.positive?) || []
        reference += @atoms[index].ligand_order || @model_neighbours[index]
        written = ([:h] if @atoms[index].hydrogens.to_i.positive?) || []
        written += @written_order[index]
        inversions = 0
        written.each_with_index do |item, i|
          written[(i + 1)..].each do |later|
            inversions += 1 if reference.index(item) > reference.index(later)
          end
        end
        # TH2 reads '@@' in the reference order and TH1 '@'; an odd
        # permutation between the written and reference orders flips
        # the mark, so the two invert INCLUSIVELY — combining them
        # with a plain disjunction mirrored every TH2 centre the
        # writer had to reorder.
        token = (chirality == 'TH2') ^ inversions.odd? ? '@@' : '@'
        # The written centre starts the component with its hydrogen in
        # the brackets: the reader takes that mark looking down the
        # hydrogen's bond, the parser's first-atom rule in reverse.
        return flip_token(token) if starts_component_with_written_hydrogen?(index)

        token
      end

      def starts_component_with_written_hydrogen?(index)
        return false unless index.zero?

        @atoms[index].hydrogens.to_i.positive? && @written_order[index].length == 3
      end

      def flip_token(token)
        token == '@' ? '@@' : '@'
      end

      # Post-order subtree sizes within the DFS tree.
      def compute_tree_size(index)
        @tree_children[index].each { |child| compute_tree_size(child) }
        @tree_size[index] = 1 + @tree_children[index].sum { |child| @tree_size[child] }
      end

      # First pass: a deterministic DFS tree. Children are visited in
      # index order; edges to already-visited atoms become closure
      # digits. Recording the tree first means a branch can never
      # walk around a ring and swallow the continuation atom.
      def build_tree(index, parent)
        @visited[index] = true
        @adjacency[index].keys.sort.each do |nb|
          if nb != parent && @visited[nb]
            @closures[index] << nb
          else
            next if @visited[nb]

            @tree_children[index] << nb
            build_tree(nb, index)
          end
        end
      end

      def emit(index, parent, incoming_kind)
        @units << [:literal, bond_token(incoming_kind, parent, index)] if parent
        @units << [:atom, index]
        @closures[index].each { |nb| ring_digit_for(index, nb) }

        children = @tree_children[index]
        return if children.empty?

        ordered = children.sort_by { |child| continuation_rank(index, child) }
        continuation, *branches = ordered

        branches.each do |child|
          @units << [:literal, '(']
          emit(child, index, @adjacency[index][child])
          @units << [:literal, ')']
        end
        emit(continuation, index, @adjacency[index][continuation])
      end

      # Lower sorts first. A closure-bearing child continues the chain
      # (SMILES writes ring-closure digits at the end of a traversal —
      # this also keeps the written atom order equal to the model's,
      # so re-parsing yields an equal model), then single/aromatic
      # bonds, then larger subtrees, then the lexicographically
      # smallest atom token (order-independent, so the canonical form
      # does not depend on how the input happened to number the atoms).
      def continuation_rank(index, child)
        kind = @adjacency[index][child]
        priority = CONTINUATION_BONDS.include?(kind) ? 0 : 1
        closure_first = @closures[child].empty? ? 1 : 0
        # The order-independent token: this rank runs inside the
        # written-order pre-pass, where stereo tokens are not yet
        # computable (and stereo does not affect the order).
        [closure_first, priority, -@tree_size[child], atom_token_for(child, stereo: false)]
      end

      def ring_digit_for(a, b)
        key = [a, b].minmax
        digit = @digit_by_edge[key]
        return digit if digit

        raise ParseError, 'too many ring closures for SMILES output' if @next_digit > 9

        digit = @next_digit.to_s
        @next_digit += 1
        @digit_by_edge[key] = digit
        # Both atom tokens carry the digit; each endpoint's list
        # receives it in encounter order.
        @digits[key.first] << digit
        @digits[key.last] << digit
        digit
      end

      def bond_token(kind, from, to)
        token = BOND_TOKENS[kind]
        raise ParseError, "#{kind} bonds have no SMILES form (v1 subset)" unless token

        # A bond inside a perceived aromatic ring is implied by the
        # lowercase atoms: writing `=`/`-` there would state Kekulé
        # alternation the canonical form does not carry.
        return '' if perceived_ring_bond?(from, to)

        return token if kind != :single && kind != :aromatic

        if kind == :single
          direction = @directions[[from, to].minmax]
          return direction == :up ? '/' : '\\' if direction

          return '' unless aromatic?(from) && aromatic?(to)

          # Explicit only when the short form would change the meaning:
          # a single bond between two aromatic atoms must be written.
          token
        else
          aromatic?(from) && aromatic?(to) ? '' : token
        end
      end

      def atom_token(index)
        atom_token_for(index, stereo: true)
      end

      # `stereo: false` gives the order-independent form for ranking
      # comparisons; the emitted token carries the corrected @/@@.
      def atom_token_for(index, stereo:)
        @plain_tokens ||= {}
        return @plain_tokens[index] if !stereo && @plain_tokens[index]

        atom = @atoms[index]
        aromatic = aromatic?(index)
        lowercase = aromatic && LOWERCASE_AROMATIC.include?(atom.element)
        hyd = writing_hydrogens(index)
        token =
          if bracket_required?(atom, aromatic, lowercase, hyd)
            bracket_token(index, atom, stereo: stereo, lowercase: lowercase, hyd: hyd)
          else
            bare_symbol(atom, lowercase)
          end
        @plain_tokens[index] = token unless stereo
        token
      end

      def bracket_required?(atom, aromatic, lowercase, hyd)
        hetero_needs_h = aromatic && lowercase && hyd&.positive? &&
                         HETERO_IMPLICIT_H.include?(atom.element)
        atom.charge || atom.isotope || !atom.hydrogens.nil? || atom.chirality ||
          atom.atom_map || hetero_needs_h ||
          (!ORGANIC.include?(atom.element) && !lowercase) ||
          (aromatic && !lowercase)
      end

      def bracket_token(index, atom, stereo:, lowercase:, hyd:)
        symbol = lowercase ? atom.element.downcase : atom.element
        t = +'['
        t << atom.isotope if atom.isotope
        t << symbol
        t << chirality_token(index) if stereo && atom.chirality
        # A bracket atom without a stated hydrogen count carries
        # none, so only a positive count writes an H at all.
        if hyd.to_i.positive?
          t << 'H'
          t << hyd.to_s unless hyd == 1
        end
        t << charge_suffix(atom.charge) if atom.charge
        t << ":#{atom.atom_map}" if atom.atom_map
        t << ']'
      end

      def bare_symbol(atom, lowercase)
        lowercase ? atom.element.downcase : atom.element
      end

      # The model's number-then-sign charge ("2+") → SMILES ("+2").
      def charge_suffix(charge)
        count = charge[/\A\d+/]
        sign = charge[-1]
        return sign unless count && count.to_i > 1

        "#{sign}#{count}"
      end
    end
  end
end

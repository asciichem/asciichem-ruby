# frozen_string_literal: true

module AsciiChem
  module Model
    # A molecule: an ordered sequence of atoms/groups with optional
    # leading stoichiometric coefficient, optional stereochemistry
    # marker (R/S/E/Z/α/β), and optional names/identifiers for CML
    # metadata round-trip.
    class Molecule < Node
      # A computed or measured property on a molecule (e.g. mw, bp).
      Property = Struct.new(:title, :value, :units, :dict_ref,
                            :convention, keyword_init: true)
      # A key-value metadata pair (provenance, instrument, etc.).
      Meta = Struct.new(:name, :content, keyword_init: true)
      # A display label attached to the molecule.
      Label = Struct.new(:value, :dict_ref, :convention, keyword_init: true)
      # A CML concise formula on the molecule.
      Formula = Struct.new(:concise, :inline, :formal_charge, :count,
                           :title, :convention, :dict_ref, keyword_init: true)

      STEREO_LETTERS = {
        "R" => :R,
        "S" => :S,
        "E" => :E,
        "Z" => :Z,
        "a" => :alpha,
        "alpha" => :alpha,
        "α" => :alpha,
        "b" => :beta,
        "beta" => :beta,
        "β" => :beta
      }.freeze

      STEREO_TO_LETTER = {
        R: "R", S: "S", E: "E", Z: "Z",
        alpha: "alpha", beta: "beta"
      }.freeze

      # The molecule-level state mark (mhchem phase glyphs, grammar
      # v0.7.0): `AgCl v` precipitates (typeset ↓), `AgCl ^` is gas
      # (↑). The model carries the SEMANTIC state; the renderers map
      # back through GLYPHS so text round-trips to the authored mark.
      STATES = {
        "v" => :precipitate,
        "^" => :gas
      }.freeze

      GLYPHS = {
        precipitate: "v",
        gas: "^"
      }.freeze

      # The molecule-level phase (mhchem's tight parenthesised form,
      # grammar v0.11.0): `NaCl(aq)`, `H_2O(l)`, `Fe(s)`, `CO_2(g)`.
      # Lowercase-only in the grammar so the group reading — element
      # symbols are capitalised — can never collide (`Fe(s)` solid
      # iron, `Fe(S)` a sulfur group). The model carries the SEMANTIC
      # phase; the renderers map back through PHASE_SPELLINGS so text
      # round-trips to the authored form.
      PHASES = {
        "aq" => :aqueous,
        "l" => :liquid,
        "s" => :solid,
        "g" => :gas
      }.freeze

      PHASE_SPELLINGS = {
        aqueous: "(aq)",
        liquid: "(l)",
        solid: "(s)",
        gas: "(g)"
      }.freeze

      attr_accessor :coefficient, :nodes, :stereo, :state, :phase, :names, :identifiers,
                    :title, :formulas, :properties, :labels, :metadata

      def initialize(nodes:, coefficient: nil, stereo: nil, state: nil, phase: nil,
                     names: [], identifiers: [], title: nil,
                     formulas: [], properties: [], labels: [], metadata: [])
        @nodes = nodes
        @coefficient = coefficient
        @stereo = stereo
        @state = state
        @phase = phase
        @names = names
        @identifiers = identifiers
        @title = title
        @formulas = formulas
        @properties = properties
        @labels = labels
        @metadata = metadata
      end

      def value_attributes
        { nodes: nodes, coefficient: coefficient, stereo: stereo,
          state: state, phase: phase, names: names, identifiers: identifiers,
          title: title, formulas: formulas, properties: properties,
          labels: labels, metadata: metadata }
      end

      def children
        nodes
      end

      # Total atom count, recursing through groups and nested molecules
      # with subscripts and multiplicities applied. `H_2O` returns 3;
      # `(OH)_2` returns 4; `2H_2O` returns 6 (coefficient multiplies).
      #
      # Single source of truth for "how many atoms in this molecule".
      # Used by linter checks (charge balance) and any caller that
      # needs an atom count without reimplementing the recursion.
      def atom_count
        nodes.sum { |node| atom_count_of(node) }
      end

      # Hill-system canonical formula: C first, then H, then others
      # alphabetically. Single source of truth for "what is the
      # canonical formula string of this molecule".
      #
      # Examples:
      #   H_2O  -> "H2O"
      #   CH_4  -> "CH4"
      #   C_2H_6O -> "C2H6O"
      #   H_2SO_4 -> "H2O4S" (no carbon, alpha sort)
      def hill_formula
        counts = element_counts
        return '' if counts.empty?

        parts = hill_sort(counts).map do |element, count|
          count == 1 ? element : "#{element}#{count}"
        end
        parts.join
      end

      # Molecular weight (sum of atomic_mass × count for each element).
      # Returns nil if any element lacks atomic mass data (unknown
      # element or unpopulated PeriodicTable entry).
      def formula_weight
        counts = element_counts
        return nil if counts.empty?

        total = 0
        counts.each do |element, count|
          mass = AsciiChem::PeriodicTable.atomic_mass(element)
          return nil unless mass

          total += mass * count
        end
        total
      end

      def stereo_letter
        STEREO_TO_LETTER.fetch(stereo) if stereo
      end

      # Hash of element symbol => total atom count, recursing through
      # groups and nested molecules with subscripts and multiplicities
      # applied. The composition half of #atom_count; #hill_formula and
      # #formula_weight build on it. Pass `with_coefficient: false` to
      # get the composition of a single molecule instance — identifiers
      # describe the substance, not the stoichiometric multiplier.
      def element_counts(with_coefficient: true)
        tally = Hash.new(0)
        multiplier = with_coefficient ? stoichiometric_coefficient : 1
        nodes.each { |node| tally_element(node, tally, multiplier) }
        tally
      end

      # The integer stoichiometric coefficient: the authored leading
      # number, or 1 when absent or not positive. Single source for
      # every consumer (reaction stoichiometry, the balance check,
      # composition) — coefficients are model data, not per-caller
      # parsing.
      def stoichiometric_coefficient
        own = coefficient&.to_i
        own && own.positive? ? own : 1
      end

      # Diagnostic form (Formula#to_s maps it over the nodes); the
      # canonical AsciiChem text is #to_text.
      def to_s
        prefix = coefficient ? "#{coefficient}" : ""
        stereo_str = stereo ? "(#{stereo_letter})-" : ""
        name_str = names.empty? ? "" : " #{names.map(&:to_s).join(', ')}"
        id_str = identifiers.empty? ? "" : " #{identifiers.map(&:to_s).join(', ')}"
        "#{stereo_str}#{prefix}Molecule[#{nodes.map(&:to_s).join(', ')}]#{name_str}#{id_str}"
      end

      private

      def tally_element(node, tally, multiplier)
        case node
        when AsciiChem::Model::Atom
          tally[node.element] += subscript_count(node) * multiplier
        when AsciiChem::Model::Group
          group_mult = node.multiplicity&.to_i
          inner_mult = group_mult && group_mult.positive? ? group_mult : 1
          node.nodes.each { |n| tally_element(n, tally, multiplier * inner_mult) }
        when AsciiChem::Model::Molecule
          coeff = node.coefficient&.to_i
          inner_mult = coeff && coeff.positive? ? coeff : 1
          node.nodes.each { |n| tally_element(n, tally, multiplier * inner_mult) }
        end
      end

      def hill_sort(counts)
        present = counts.reject { |_, count| count.zero? }
        carbon = present.key?('C') ? [['C', present['C']]] : []
        hydrogen = present.key?('H') ? [['H', present['H']]] : []
        others = present.reject { |el, _| %w[C H].include?(el) }.sort
        carbon + hydrogen + others
      end

      def atom_count_of(node)
        case node
        when AsciiChem::Model::Atom
          subscript_count(node)
        when AsciiChem::Model::Group
          group_count(node)
        when AsciiChem::Model::Molecule
          nested_molecule_count(node)
        else
          0
        end
      end

      def subscript_count(atom)
        sub = atom.subscript_count
        sub&.positive? ? sub : 1
      end

      def group_count(group)
        inner = group.nodes.sum { |n| atom_count_of(n) }
        mult = group.multiplicity&.to_i
        mult && mult.positive? ? inner * mult : inner
      end

      def nested_molecule_count(mol)
        coefficient = mol.coefficient&.to_i
        coeff = coefficient && coefficient.positive? ? coefficient : 1
        mol.atom_count * coeff
      end
    end
  end
end

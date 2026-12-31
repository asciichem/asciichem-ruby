# frozen_string_literal: true

module AsciiChem
  module Quantities
    # Oxidation-state assignment (asciichem-ruby#352): standard rules for
    # the fixed elements, hydrogen, oxygen and the halogens, then charge
    # conservation for the remaining elements. Ambiguous or fractional
    # assignments raise Quantities::Error instead of guessing.
    module Oxidation
      # Elements with a single standard oxidation state in common compounds.
      FIXED = {
        'F' => -1,
        'Li' => 1, 'Na' => 1, 'K' => 1, 'Rb' => 1, 'Cs' => 1,
        'Be' => 2, 'Mg' => 2, 'Ca' => 2, 'Sr' => 2, 'Ba' => 2,
        'Al' => 3, 'Sc' => 3, 'Zn' => 2, 'Ag' => 1
      }.freeze

      METALS = %w[Li Na K Rb Cs Be Mg Ca Sr Ba Al Sc Ti V Cr Mn Fe Co Ni Cu Zn Ag Sn Pb Bi U].freeze
      NONMETALS = %w[B C N O F Si P S Cl As Se Br I].freeze
      HALOGENS = %w[Cl Br I].freeze
      # Partners that make oxygen a variable element (peroxides and
      # superoxides: H2O2, Na2O2, KO2) — transition-metal oxoanions keep
      # the standard O = -2.
      ALKALI_LIKE = %w[H Li Na K Rb Cs Be Mg Ca Sr Ba].freeze

      # Candidate states for elements solved by charge conservation when
      # more than one element type is unassigned (bounded search; no
      # guessing — zero or multiple hits raise).
      CANDIDATES = {
        'S' => [-2, 0, 2, 4, 6],
        'N' => [-3, 0, 1, 2, 3, 4, 5],
        'P' => [-3, 0, 3, 5],
        'Cl' => [-1, 1, 3, 5, 7],
        'Br' => [-1, 1, 3, 5, 7],
        'I' => [-1, 1, 3, 5, 7],
        'C' => [-4, -3, -2, -1, 0, 1, 2, 3, 4],
        'Fe' => [2, 3],
        'Cu' => [1, 2],
        'Mn' => [2, 3, 4, 6, 7],
        'Cr' => [2, 3, 6],
        'O' => [-2, -1, 1, 2]
      }.freeze

      module_function

      # +input+ is AsciiChem source text or a Model::Formula. Returns an
      # OxidationResult: the canonical text, every atom with its state
      # (authored order, 0-based index), and the state per element.
      def oxidation(input)
        formula = input.is_a?(Model::Formula) ? input : AsciiChem.parse(input.to_s)
        raise Quantities::Error, 'oxidation needs a formula, not a reaction' if reaction?(formula)

        composition = Composition.formula(formula)
        elements = composition.elements.reject { |_, count| count.zero? }
        raise Quantities::Error, 'oxidation needs a chemical formula' if elements.empty?

        states = assign(elements, composition.charge)
        build(formula, elements, states)
      end

      def reaction?(formula)
        formula.nodes.any? { |node| node.is_a?(Model::Reaction) || node.is_a?(Model::ReactionCascade) }
      end

      def assign(elements, charge)
        return elements.keys.to_h { |el| [el, 0] } if elements.length == 1 && charge.zero?

        states = {}
        assign_fixed(elements, states)
        assign_hydrogen(elements, states)
        assign_oxygen(elements, states)
        assign_halogens(elements, states)
        solve_remaining(elements, charge, states)
        states
      end

      def assign_fixed(elements, states)
        FIXED.each { |element, state| states[element] = state if elements.key?(element) }
      end

      def assign_hydrogen(elements, states)
        return unless elements.key?('H') && !states.key?('H')

        partners = elements.keys - ['H']
        states['H'] = if partners.empty?
                        0
                      elsif partners.any? { |p| NONMETALS.include?(p) }
                        1
                      elsif partners.all? { |p| METALS.include?(p) }
                        -1
                      end
      end

      # Oxygen is -2 except where F or peroxide/superoxide chemistry makes
      # it a variable element — then charge conservation decides (H2O2 ->
      # -1, OF2 -> +2, HOF -> 0).
      def assign_oxygen(elements, states)
        return unless elements.key?('O') && !states.key?('O')

        return if elements.key?('F')
        return if oxygen_variable?(elements)

        states['O'] = -2
      end

      def oxygen_variable?(elements)
        return false if elements.fetch('O') < 2

        others = elements.keys - ['O']
        others.empty? || others.all? { |el| ALKALI_LIKE.include?(el) }
      end

      def assign_halogens(elements, states)
        return if elements.key?('O') || elements.key?('F')

        HALOGENS.each { |el| states[el] = -1 if elements.key?(el) && !states.key?(el) }
      end

      def solve_remaining(elements, charge, states)
        known = states.sum { |el, state| state * elements[el] }
        remaining = charge - known
        unknown = elements.keys - states.keys
        if unknown.empty?
          raise mismatch(charge, known) unless remaining.zero?

          return
        end

        unknown.length == 1 ? solve_single(unknown.first, elements, remaining, states) : solve_multiple(unknown, elements, remaining, states)
      end

      def solve_single(element, elements, remaining, states)
        count = elements[element]
        unless (remaining % count).zero?
          raise Quantities::Error,
                "cannot assign oxidation states: #{element} would need the fractional state #{Rational(remaining, count)}"
        end

        states[element] = remaining / count
      end

      def solve_multiple(unknown, elements, remaining, states)
        candidates = unknown.map do |el|
          candidates_for(el)
        end
        solutions = valid_combinations(unknown, candidates, elements, remaining)
        if solutions.empty?
          raise Quantities::Error,
                "cannot assign oxidation states: no consistent assignment for #{unknown.join(', ')}"
        end
        if solutions.length > 1
          raise Quantities::Error,
                "cannot assign oxidation states: ambiguous assignment for #{unknown.join(', ')}"
        end

        unknown.zip(solutions.first).each { |el, state| states[el] = state }
      end

      def candidates_for(element)
        CANDIDATES.fetch(element) do
          raise Quantities::Error,
                "cannot assign oxidation states: no candidate states for #{element}"
        end
      end

      def valid_combinations(unknown, candidates, elements, remaining)
        lists = candidates.reduce([[]]) do |acc, states|
          acc.flat_map { |prefix| states.map { |s| prefix + [s] } }
        end
        lists.select do |combo|
          combo.each_with_index.sum { |state, i| state * elements[unknown[i]] } == remaining
        end
      end

      def mismatch(charge, known)
        Quantities::Error.new("cannot assign oxidation states: the assigned states sum to #{known}, not the overall charge #{charge}")
      end

      def build(formula, elements, states)
        by_element = hill_order(elements).map { |el, _| { element: el, oxidation_state: states[el] } }
        atoms = collect_atoms(formula).each_with_index.map do |atom, index|
          { index: index, element: atom.element, oxidation_state: states[atom.element] }
        end
        OxidationResult.new(formula: formula.to_text, atoms: atoms, by_element: by_element)
      end

      def hill_order(elements)
        return elements.sort unless elements.key?('C')

        carbon = [['C', elements['C']]]
        hydrogen = elements.key?('H') ? [['H', elements['H']]] : []
        carbon + hydrogen + elements.except('C', 'H').sort
      end

      def collect_atoms(formula)
        atoms = []
        walk_atoms(formula, atoms)
        atoms
      end

      def walk_atoms(node, atoms)
        case node
        when Model::Formula, Model::Molecule, Model::Group
          node.nodes.each { |child| walk_atoms(child, atoms) }
        when Model::Adduct
          node.components.each { |child| walk_atoms(child, atoms) }
        when Model::Atom
          atoms << node
        end
      end

      # Human line: `H_2SO_4: H +1, S +6, O -2`.
      def format(result)
        parts = result.by_element.map { |row| "#{row[:element]} #{signed(row[:oxidation_state])}" }
        "#{result.formula}: #{parts.join(', ')}"
      end

      def signed(value)
        value.positive? ? "+#{value}" : value.to_s
      end
    end
  end
end

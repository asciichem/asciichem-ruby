# frozen_string_literal: true

module AsciiChem
  module Quantities
    # Molar mass (standard atomic weights) and exact mass (isotope-aware
    # monoisotopic mass) with the element composition (asciichem-ruby#352).
    module Mass
      MOLAR_DECIMALS = 4
      EXACT_DECIMALS = 6
      FRACTION_DECIMALS = 6

      module_function

      # +input+ is AsciiChem source text or a Model::Formula. Returns
      # a MassResult (the formula's canonical text, molar mass, exact
      # mass, and the composition rows in Hill order).
      def mass(input)
        formula = input.is_a?(Model::Formula) ? input : AsciiChem.parse(input.to_s)
        raise Quantities::Error, 'mass needs a formula, not a reaction' if formula.nodes.any? { |node| reaction?(node) }

        composition = Composition.formula(formula)
        raise Quantities::Error, 'mass needs a chemical formula' if composition.elements.empty?

        molar = molar_mass(composition.elements)
        result(formula, composition, molar)
      end

      def reaction?(node)
        node.is_a?(Model::Reaction) || node.is_a?(Model::ReactionCascade)
      end

      def result(formula, composition, molar)
        MassResult.new(
          formula: formula.to_text,
          molar_mass: round_or_nil(molar, MOLAR_DECIMALS),
          exact_mass: round_or_nil(exact_mass(composition.isotopes), EXACT_DECIMALS),
          composition: composition_rows(composition.elements, molar)
        )
      end

      def molar_mass(elements)
        elements.sum do |element, count|
          mass = AsciiChem::PeriodicTable.atomic_mass(element)
          return nil unless mass

          mass * count
        end.to_f
      end

      def exact_mass(isotopes)
        total = 0.0
        isotopes.each do |element, by_isotope|
          by_isotope.each do |isotope, count|
            mass = isotope_mass(element, isotope)
            return nil unless mass

            total += mass * count
          end
        end
        total
      end

      # A labelled isotope uses its nuclide mass (an isotope outside the
      # table falls back to its nominal mass number); an unlabelled atom
      # uses the element's most abundant (monoisotopic) mass.
      def isotope_mass(element, isotope)
        return AsciiChem::PeriodicTable.monoisotopic_mass(element) if isotope.empty?

        AsciiChem::PeriodicTable.nuclide_mass(element, isotope) || isotope.to_f
      end

      def composition_rows(elements, molar)
        hill_order(elements).map do |element, count|
          mass = AsciiChem::PeriodicTable.atomic_mass(element)
          fraction = mass && molar && molar.positive? ? round(mass * count / molar, FRACTION_DECIMALS) : nil
          { element: element, count: count, mass_fraction: fraction }
        end
      end

      # Hill order: with carbon — C, then H, then the rest
      # alphabetically; without carbon — everything alphabetically.
      def hill_order(elements)
        present = elements.reject { |_, count| count.zero? }
        return present.sort unless present.key?('C')

        carbon = [['C', present['C']]]
        hydrogen = present.key?('H') ? [['H', present['H']]] : []
        carbon + hydrogen + present.except('C', 'H').sort
      end

      def round_or_nil(value, digits)
        value.nil? ? nil : round(value, digits)
      end

      def round(value, digits)
        value.to_f.round(digits)
      end

      # Human line: `H_2O: 18.015 g/mol (exact 18.0106)`.
      def format(result)
        line = "#{result.formula}: "
        line << (result.molar_mass ? Kernel.format('%.3f', result.molar_mass) : 'unknown')
        line << ' g/mol'
        line << Kernel.format(' (exact %.4f)', result.exact_mass) if result.exact_mass
        line
      end
    end
  end
end

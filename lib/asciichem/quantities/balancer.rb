# frozen_string_literal: true

module AsciiChem
  module Quantities
    # Equation balancer (asciichem-ruby#352): solves the smallest
    # positive integer stoichiometric coefficients over element and
    # charge conservation by exact rational Gaussian elimination.
    # Reactions with no positive solution (or an underdetermined one)
    # raise Quantities::Error with the reason.
    module Balancer
      module_function

      # +input+ is AsciiChem source text or a Model::Formula. Returns
      # the Formula whose Reaction carries the balanced coefficients
      # (a coefficient of 1 is omitted).
      def balance(input)
        formula = input.is_a?(Model::Formula) ? input : AsciiChem.parse(input.to_s)
        reaction = formula.nodes.grep(Model::Reaction).first
        raise Quantities::Error, 'cannot balance: the input is not a reaction (expected ->)' unless reaction

        species = reaction.reactants + reaction.products
        coefficients = solve(species, reaction.reactants.length)
        apply_coefficients(species, coefficients)
        formula
      end

      def solve(species, reactant_count)
        compositions = species.map { |node| Composition.species(node) }
        rows = constraint_rows(compositions, reactant_count)
        basis = nullspace(rows, species.length)
        if basis.empty?
          raise Quantities::Error,
                "cannot balance: no combination of these #{species.length} species conserves every element and charge"
        end
        if basis.length > 1
          raise Quantities::Error,
                "cannot balance: underdetermined — #{basis.length} independent balances exist"
        end

        positive_integers(basis.first, species)
      end

      # One row per element (sorted) plus the charge row when any species
      # is charged. Reactants are positive columns, products negative.
      def constraint_rows(compositions, reactant_count)
        elements = compositions.flat_map { |c| c.elements.keys }.uniq.sort
        signs = compositions.each_index.map { |i| i < reactant_count ? 1 : -1 }
        rows = elements.map do |element|
          compositions.each_with_index.map { |c, i| c.elements.fetch(element, 0) * signs[i] }
        end
        rows << compositions.each_with_index.map { |c, i| c.charge * signs[i] } unless compositions.all? { |c| c.charge.zero? }
        rows
      end

      def nullspace(rows, ncols)
        matrix = rows.map { |row| row.map(&:to_r) }
        pivot_cols = row_reduce!(matrix, ncols)
        (0...ncols).to_a.reject { |c| pivot_cols.include?(c) }.map do |free|
          vector = Array.new(ncols, 0r)
          vector[free] = 1r
          pivot_cols.each_with_index { |col, row| vector[col] = -matrix[row][free] }
          vector
        end
      end

      def row_reduce!(matrix, ncols)
        pivot_cols = []
        row = 0
        ncols.times do |col|
          pivot = (row...matrix.length).find { |r| !matrix[r][col].zero? }
          next unless pivot

          matrix[row], matrix[pivot] = matrix[pivot], matrix[row]
          divisor = matrix[row][col]
          matrix[row] = matrix[row].map { |value| value / divisor }
          matrix.each_with_index do |other, r|
            next if r == row || other[col].zero?

            factor = other[col]
            matrix[r] = other.each_with_index.map { |value, c| value - (factor * matrix[row][c]) }
          end
          pivot_cols << col
          row += 1
          break if row == matrix.length
        end
        pivot_cols
      end

      def positive_integers(vector, species)
        integers = to_integers(vector)
        integers = integers.map(&:abs) if integers.all? { |n| n <= 0 }
        unless integers.all?(&:positive?)
          zero = integers.each_index.select { |i| integers[i] <= 0 }
          names = zero.map { |i| species[i].to_text }.join(', ')
          raise Quantities::Error, "cannot balance: no positive integer solution (#{names})"
        end
        divisor = integers.reduce(:gcd)
        integers.map { |n| n / divisor }
      end

      def to_integers(vector)
        denominator = vector.reduce(1) { |lcm, value| lcm.lcm(value.denominator) }
        vector.map { |value| (value * denominator).to_i }
      end

      def apply_coefficients(species, coefficients)
        species.each_with_index do |node, i|
          n = coefficients[i]
          raise Quantities::Error, 'cannot balance: only molecules can carry a coefficient' if n > 1 && !node.is_a?(Model::Molecule)

          node.coefficient = n > 1 ? n.to_s : nil
        end
      end
    end
  end
end

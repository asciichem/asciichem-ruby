# frozen_string_literal: true

module AsciiChem
  module Quantities
    # Walks a model formula and tallies atoms: element counts, isotope
    # labels, and the overall formal charge. Shared by the balancer,
    # the mass calculator, and oxidation-state assignment.
    module Composition
      Result = Struct.new(:elements, :isotopes, :charge, keyword_init: true)

      module_function

      # The composition of one species (a reaction term): the species'
      # own stoichiometric coefficient is NOT applied — it is the
      # unknown the balancer solves for. Coefficients of nested
      # molecules, adduct components and group multiplicities are
      # applied.
      def species(node)
        tally(node, top: true)
      end

      # The composition of a whole formula: every stoichiometric
      # coefficient is applied (`2H_2O` counts two waters; the `5` of
      # `CuSO4 . 5H2O` counts five).
      def formula(node)
        tally(node, top: false)
      end

      def tally(node, top:)
        acc = { elements: Hash.new(0), isotopes: Hash.new { |h, k| h[k] = Hash.new(0) }, charge: 0 }
        walk(node, acc, 1, top: top)
        Result.new(elements: acc[:elements].to_h, isotopes: acc[:isotopes].transform_values(&:to_h),
                   charge: acc[:charge])
      end

      def walk(node, acc, mult, top:)
        case node
        when Model::Formula
          node.nodes.each { |child| walk(child, acc, mult, top: false) }
        when Model::Molecule
          coefficient = top ? 1 : node.stoichiometric_coefficient
          node.nodes.each { |child| walk(child, acc, mult * coefficient, top: false) }
        when Model::Group
          node.nodes.each { |child| walk(child, acc, mult * group_multiplier(node), top: false) }
        when Model::Adduct
          node.components.each { |component| walk(component, acc, mult, top: false) }
        when Model::Atom
          walk_atom(node, acc, mult)
        when Model::Bond, Model::EmbeddedMath, Model::Text, Model::ElectronConfiguration
          nil
        else
          raise Quantities::Error, "cannot compose #{node.class}: unsupported node kind"
        end
      end

      def walk_atom(atom, acc, mult)
        count = atom.subscript_count
        raise Quantities::Error, "cannot compose variable-subscript atom #{atom.element}" if count.nil?

        count = 1 if count.zero?
        total = count * mult
        acc[:elements][atom.element] += total
        acc[:isotopes][atom.element][atom.isotope || ""] += total
        # A formal charge on an atom is the species charge as authored
        # (`SO_4^2-` carries 2- on the O atom) — not multiplied by the
        # atom's subscript count.
        acc[:charge] += charge_value(atom.charge) * mult
      end

      def group_multiplier(group)
        mult = group.multiplicity&.to_i
        mult&.positive? ? mult : 1
      end

      # Integer formal charge from a canonical charge string
      # ("2+", "+", "-", "3-", and the legacy prefix forms "+2", "-1").
      def charge_value(charge)
        return 0 if charge.nil? || charge.to_s.empty?

        text = charge.to_s
        if (match = text.match(/\A(\d+)([+-])\z/))
          sign = match[2]
          value = match[1].to_i
        elsif (match = text.match(/\A([+-])(\d+)\z/))
          sign = match[1]
          value = match[2].to_i
        elsif ["+", "-"].include?(text)
          sign = text
          value = 1
        else
          raise Quantities::Error, "unrecognised charge #{charge.inspect}"
        end
        sign == "+" ? value : -value
      end
    end
  end
end

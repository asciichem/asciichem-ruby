# frozen_string_literal: true

module AsciiChem
  module Linter
    # Reaction-centre validation for atom-mapped mechanism flows (#351).
    #
    # A flow endpoint that names an atom map (`flow: :2 > :3`) binds
    # the electron-flow arrow to mapped atoms in the step's reaction:
    #
    # - `unmapped-flow` (error): a mapped source atom is absent from
    #   the reactants, or a mapped target atom is absent from the
    #   products.
    # - `flow-source-not-broken` (error): the mapped source atom's
    #   bond-order sum did not decrease across the step (it lost no
    #   bond/electron pair).
    # - `flow-target-not-formed` (error): the mapped target atom's
    #   bond-order sum did not increase across the step.
    # - `unmapped-flow` (warning): a flow endpoint is plain verbatim
    #   text with no atom map, so it cannot be checked.
    #
    # Plain-text flows keep their historical opaqueness (a warning,
    # never an error); mapped flows are validated against the parsed
    # step reaction's reactant and product structures.
    class MechanismFlowCheck < Base
      register :mechanism_flow

      BOND_ORDERS = {
        single: 1.0, double: 2.0, triple: 3.0, quadruple: 4.0,
        wedge: 1.0, hash: 1.0, dative: 1.0, wavy: 1.0,
        aromatic: 1.5
      }.freeze

      def run(formula)
        diagnostics = []
        walk(formula) do |node|
          next unless node.is_a?(AsciiChem::Model::Mechanism)

          node.steps.each { |step| check_step(step, node, diagnostics) }
        end
        diagnostics
      end

      private

      def check_step(step, mechanism, diagnostics)
        flows = step.flows || []
        return if flows.empty?

        reaction = mapped_flows?(flows) ? reaction_for(step) : nil
        reactants = reaction ? bond_orders(reaction.reactants) : {}
        products = reaction ? bond_orders(reaction.products) : {}

        flows.each do |flow|
          check_flow(step, flow, mechanism, reactants, products, diagnostics)
        end
      end

      def mapped_flows?(flows)
        flows.any? { |flow| flow.source_map || flow.target_map }
      end

      def reaction_for(step)
        node = AsciiChem.parse(step.reaction).nodes.first
        node.is_a?(Model::Reaction) ? node : nil
      rescue AsciiChem::ParseError
        nil
      end

      # Map id => bond-order sum of the mapped atom(s) on one side of
      # the step reaction. Isolated mapped atoms carry 0.0.
      def bond_orders(side)
        sums = Hash.new(0.0)
        Array(side).each do |term|
          next unless term.is_a?(Model::Molecule)

          atoms, edges = Structure::Graph.build(term)
          mapped = {}
          atoms.each_with_index do |atom, index|
            mapped[index] = atom.atom_map if atom.atom_map
          end
          mapped.each_value { |map| sums[map] ||= 0.0 }
          edges.each do |edge|
            order = BOND_ORDERS.fetch(edge.kind, 1.0)
            sums[mapped[edge.from]] += order if mapped.key?(edge.from)
            sums[mapped[edge.to]] += order if mapped.key?(edge.to)
          end
        end
        sums
      end

      def check_flow(step, flow, mechanism, reactants, products, diagnostics)
        label = step.label.inspect
        unmapped = []
        if flow.source_map
          check_source(flow.source_map, label, reactants, products, mechanism, diagnostics)
        else
          unmapped << "source #{flow.source.inspect}"
        end
        if flow.target_map
          check_target(flow.target_map, label, reactants, products, mechanism, diagnostics)
        else
          unmapped << "target #{flow.target.inspect}"
        end
        return if unmapped.empty?

        diagnostics << warning(
          "unmapped-flow: step #{label} flow #{flow.source} > #{flow.target} " \
          "has no atom map on #{unmapped.join(' and ')}",
          node: mechanism
        )
      end

      def check_source(map, label, reactants, products, mechanism, diagnostics)
        unless reactants.key?(map)
          diagnostics << error(
            "unmapped-flow: step #{label} flow source :#{map} is not in the reactants",
            node: mechanism
          )
          return
        end
        before = reactants[map]
        after = products.fetch(map, 0.0)
        return if after < before

        diagnostics << error(
          "flow-source-not-broken: step #{label} atom map :#{map} keeps its bonds " \
          "(bond order #{format_order(before)} -> #{format_order(after)})",
          node: mechanism
        )
      end

      def check_target(map, label, reactants, products, mechanism, diagnostics)
        unless products.key?(map)
          diagnostics << error(
            "unmapped-flow: step #{label} flow target :#{map} is not in the products",
            node: mechanism
          )
          return
        end
        before = reactants.fetch(map, 0.0)
        after = products[map]
        return if after > before

        diagnostics << error(
          "flow-target-not-formed: step #{label} atom map :#{map} gains no bond " \
          "(bond order #{format_order(before)} -> #{format_order(after)})",
          node: mechanism
        )
      end

      def format_order(value)
        value == value.to_i ? value.to_i.to_s : format('%.1f', value)
      end
    end
  end
end

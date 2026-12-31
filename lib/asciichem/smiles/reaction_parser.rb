# frozen_string_literal: true

module AsciiChem
  module Smiles
    # Parses reaction SMILES — `reactants>agents>products` — into a
    # forward Model::Reaction (#348). Each side is an ordinary SMILES
    # (dot-disconnected components become separate species); the
    # agents section maps to the reaction's above-arrow condition text
    # as the canonical AsciiChem spelling of the agent molecules
    # joined by the adduct connective ` . `, so `CCO>O>>` gives an
    # above condition `C-C-O . O` that round-trips through the model.
    class ReactionParser
      def initialize(source)
        @source = source
      end

      def parse
        parts = @source.split('>', -1)
        unless parts.length == 3
          raise ParseError,
                "reaction SMILES needs two '>' separators (reactants>agents>products): #{@source.inspect}"
        end

        reactants = side(parts[0], 'reactant')
        agents = side(parts[1], 'agent')
        products = side(parts[2], 'product')
        if reactants.empty? || products.empty?
          raise ParseError,
                "reaction SMILES needs at least one reactant and one product: #{@source.inspect}"
        end

        conditions =
          if agents.empty?
            nil
          else
            Model::Reaction::Conditions.new(
              above: agents.map(&:to_text).join(' . ')
            )
          end
        Model::Reaction.new(
          reactants: reactants, products: products,
          arrow: :forward, conditions: conditions
        )
      end

      private

      def side(segment, label)
        text = segment.strip
        return [] if text.empty?

        formula = Parser.new(text).parse
        formula.nodes.map do |node|
          raise ParseError, "reaction SMILES #{label} #{text.inspect} did not parse to a molecule" unless node.is_a?(Model::Molecule)

          node
        end
      end
    end
  end
end

# frozen_string_literal: true

module AsciiChem
  module Smiles
    # Model reaction → reaction SMILES (`reactants>agents>products`).
    #
    # Where the model fits the format: forward arrows only; no
    # below-arrow conditions; no stoichiometric coefficients (SMILES
    # has no stoichiometry field); no phase or state marks. The
    # agents section is reconstructed from the above condition text:
    # the text must parse as molecules (a molecule or an adduct of
    # molecules); any other condition text has no reaction SMILES
    # form and raises.
    class ReactionWriter
      def initialize(reaction)
        @reaction = reaction
      end

      def write
        unless @reaction.arrow == :forward
          raise ParseError,
                "#{@reaction.arrow} arrows have no reaction SMILES form (forward only)"
        end

        conditions = @reaction.conditions
        below = conditions&.below
        raise ParseError, 'conditions below the arrow have no reaction SMILES form' if below && !below.to_s.strip.empty?

        agents = agent_smiles(conditions&.above)
        "#{side(@reaction.reactants, 'reactant')}>#{agents}>#{side(@reaction.products, 'product')}"
      end

      private

      def side(terms, label)
        terms.map { |term| term_smiles(term, label) }.join('.')
      end

      def term_smiles(term, label)
        unless term.is_a?(Model::Molecule)
          raise ParseError,
                "#{term.class} has no reaction SMILES form as a #{label} (molecules only)"
        end
        if term.stoichiometric_coefficient != 1
          raise ParseError,
                "stoichiometric coefficient #{term.coefficient} has no reaction SMILES form"
        end
        if term.state || term.phase || term.stereo || term.coefficient
          raise ParseError,
                "#{label} #{term.to_text.inspect} carries a coefficient, stereo, phase, or state mark with no reaction SMILES form"
        end

        Writer.new(term).write
      end

      # The above condition text is the canonical AsciiChem text of
      # the agent molecules joined by the adduct connective. Parse it
      # back: a molecule is one agent, an adduct is its components.
      def agent_smiles(above)
        text = above.to_s.strip
        return '' if text.empty?

        formula = parse_condition(text)
        molecules = formula.nodes.flat_map { |node| condition_molecules(node, text) }
        raise ParseError, "agent condition #{text.inspect} names no molecule" if molecules.empty?

        molecules.map { |molecule| term_smiles(molecule, 'agent') }.join('.')
      end

      def parse_condition(text)
        AsciiChem.parse(text)
      rescue AsciiChem::ParseError => e
        raise ParseError,
              "agent condition #{text.inspect} has no reaction SMILES form (#{e.message})"
      end

      def condition_molecules(node, text)
        case node
        when Model::Molecule then [node]
        when Model::Adduct
          node.components.flat_map { |component| condition_molecules(component, text) }
        else
          raise ParseError,
                "agent condition #{text.inspect} contains #{node.class}, which has no reaction SMILES form"
        end
      end
    end
  end
end

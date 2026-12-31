# frozen_string_literal: true

require "parslet"

module AsciiChem
  # SMILES ingestion and emission for the semantic model
  # (TODO.v2 09; TODO.impl 57). SMILES is an input syntax for the one
  # semantic model — parsed molecules are ordinary `Model::Molecule`s
  # with explicit bonds and ring closures, renderable by every
  # formatter.
  #
  # Supported: chirality `@`/`@@`, E/Z bond directions `/` `\`,
  # reaction atom maps (`[C:1]` → `Atom#atom_map`), rings, branches,
  # and reaction SMILES (`reactants>agents>products`, #348). SMARTS
  # query features (wildcards `*`, `[#6]`, `[NX3]`, `!`, `&`, `|`,
  # `~`, recursive `$(...)`) reject with an explicit ParseError —
  # `parse_smarts` accepts the SMILES-compatible subset and rejects
  # the rest; query features are never silently mis-handled as SMILES.
  module Smiles
    autoload :Parser, "asciichem/smiles/parser"
    autoload :Writer, "asciichem/smiles/writer"
    autoload :ReactionParser, "asciichem/smiles/reaction_parser"
    autoload :ReactionWriter, "asciichem/smiles/reaction_writer"

    class << self
      # Parses a SMILES string into a Model::Formula with one
      # Molecule per dot-disconnected component.
      def parse(smiles)
        Limits.check!(smiles, nesting: false)
        Parser.new(smiles).parse
      end

      # Parses a reaction SMILES (`reactants>agents>products`) into a
      # forward Model::Reaction. Agents land in the reaction's above
      # condition text as the canonical AsciiChem spelling of the
      # agent molecules joined by ` . ` (the adduct connective).
      def parse_reaction(source)
        Limits.check!(source, nesting: false)
        ReactionParser.new(source).parse
      end

      # Parses the SMILES-compatible SMARTS subset. Every SMILES form
      # parses identically; a SMARTS query feature raises ParseError
      # naming the feature (the v1 decision: reject explicitly, never
      # treat a query atom as a SMILES atom).
      def parse_smarts(source)
        Limits.check!(source, nesting: false)
        Parser.new(source).parse
      end

      # Emits deterministic SMILES (DFS from the first atom,
      # neighbours in creation order, ring digits assigned in
      # encounter order). Not a canonical-rank algorithm; the
      # stability property `write(parse(write(x))) == write(x)`
      # holds and is spec'd.
      def write(node)
        case node
        when AsciiChem::Model::Formula
          node.nodes.map { |m| Writer.new(m).write }.join(".")
        when AsciiChem::Model::Molecule
          Writer.new(node).write
        else
          raise AsciiChem::ParseError,
                "#{node.class} has no SMILES form (molecules and formulas of molecules only)"
        end
      end

      # Emits reaction SMILES for a forward Model::Reaction (or a
      # Formula holding one). The above-arrow condition is read back
      # as molecules (the agent molecules); below-arrow conditions,
      # non-forward arrows, stoichiometric coefficients, and phase or
      # state marks have no reaction SMILES form and raise.
      def write_reaction(node)
        reaction =
          case node
          when AsciiChem::Model::Formula
            raise AsciiChem::ParseError, "formula is not a single reaction" unless node.nodes.length == 1

            node.nodes.first
          else node
          end
        raise AsciiChem::ParseError, "#{reaction.class} has no reaction SMILES form" unless reaction.is_a?(AsciiChem::Model::Reaction)

        ReactionWriter.new(reaction).write
      end
    end
  end
end

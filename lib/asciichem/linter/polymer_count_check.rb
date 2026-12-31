# frozen_string_literal: true

module AsciiChem
  module Linter
    # Validates polymerization degrees on Polymer nodes (asciichem-ruby#353):
    # the outer `n` parameter is required and must be a positive integer
    # or "unknown"; each block's `count`, when present, must also be a
    # positive integer or "unknown". Zero, leading-zero spellings, and
    # non-numeric values are errors. The parser accepts any authored
    # value; this check judges the chemistry.
    class PolymerCountCheck < Base
      register :polymer_count

      DEGREE_PATTERN = /\A[1-9]\d*\z/

      def run(formula)
        diagnostics = []
        walk(formula) do |node|
          next unless node.is_a?(AsciiChem::Model::Polymer)

          check_degree(node, diagnostics)
          node.blocks.each { |block| check_block_count(node, block, diagnostics) }
        end
        diagnostics
      end

      private

      def check_degree(polymer, diagnostics)
        value = polymer.params && polymer.params["n"]
        if value.nil?
          diagnostics << error(
            "polymer #{label(polymer)} needs a degree of polymerization (n=positive integer or unknown)",
            node: polymer
          )
          return
        end
        return if valid_degree?(value)

        diagnostics << error(
          "polymer #{label(polymer)} has invalid degree of polymerization #{value.inspect} " \
          "(n=positive integer or unknown)",
          node: polymer
        )
      end

      def check_block_count(polymer, block, diagnostics)
        count = block.count
        return if count.nil? || valid_degree?(count)

        diagnostics << error(
          "polymer #{label(polymer)} has invalid block count #{count.inspect} " \
          "(positive integer or unknown)",
          node: polymer
        )
      end

      def valid_degree?(value)
        value.to_s == "unknown" || DEGREE_PATTERN.match?(value.to_s)
      end

      def label(polymer)
        polymer.name || "unnamed"
      end
    end
  end
end

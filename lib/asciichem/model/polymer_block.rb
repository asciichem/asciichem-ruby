# frozen_string_literal: true

module AsciiChem
  module Model
    # One repeat-unit block of a Polymer: an optional name, an optional
    # block degree of polymerization (`count`), and the repeat-unit
    # fragment nodes (`block[PS](n=100){CH_2-CH(C_6H_5)}`).
    class PolymerBlock < Node
      attr_accessor :name, :count, :nodes

      def initialize(name: nil, count: nil, nodes: [])
        @name = name
        @count = count
        @nodes = nodes || []
      end

      def value_attributes
        { name: name, count: count, nodes: nodes }
      end

      def children
        []
      end

      def diagnostic_label
        "PolymerBlock(#{name || 'unnamed'})"
      end
    end
  end
end

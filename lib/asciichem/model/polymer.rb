# frozen_string_literal: true

module AsciiChem
  module Model
    # A polymer: one or more repeat-unit blocks with a degree of
    # polymerization and optional metadata (asciichem-ruby#353).
    #
    # Syntax:
    #   polymer[PE](n=1000,head=H,tail=H){CH_2-CH_2}
    #   polymer[PS-b-PMMA](n=2){
    #     block[PS](n=100){CH_2-CH(C_6H_5)} . block[PMMA](n=200){CH_2-C(CH_3)(CO_2CH_3)}
    #   }
    #
    # `params` keeps only the authored key/value pairs (string keys,
    # authored order); the canonical Text output orders them through
    # PARAM_ORDER. The repeat-unit fragment of each block is a normal
    # AsciiChem node list.
    class Polymer < Node
      # Canonical parameter order for the Text formatter and renderers.
      # Single source of truth for the outer parameter set.
      PARAM_ORDER = %w[n head tail dispersity tacticity type ratio].freeze

      attr_accessor :name, :params, :blocks

      def initialize(name: nil, params: {}, blocks: [])
        @name = name
        @params = params || {}
        @blocks = blocks || []
      end

      def value_attributes
        { name: name, params: params, blocks: blocks }
      end

      # Repeat-unit boundaries are not traversed: element/valence
      # linters (and any other walker) skip inside repeat units, as the
      # design's "element/valence checks skip repeat-unit boundaries".
      def children
        []
      end

      def diagnostic_label
        "Polymer(#{name || 'unnamed'})"
      end
    end
  end
end

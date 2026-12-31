# frozen_string_literal: true

module AsciiChem
  module Model
    # A reaction mechanism: multi-step pathway with spectators.
    #
    # Syntax:
    #   mechanism{
    #     step1: A + B -> C
    #     step2: C -> D + E | flow: C > D; C-B > D
    #     spectator: Na+
    #   }
    #
    # A step's value is its reaction, optionally followed by
    # `| flow: SOURCE > TARGET` clauses (semicolon-separated) naming
    # the electron-flow arrows drawn for that step. An endpoint may be
    # a verbatim string or an atom-map reference `:N` (the #348 atom
    # map annotation's number), which binds the electron-flow arrow to
    # the mapped atom for reaction-centre validation (#351):
    #
    #   step2: C@map(1)-Br@map(2) -> C@map(1) + Br@map(2) | flow: :2 > :1
    #
    # `source_map` / `target_map` carry the map digits when the
    # endpoint is a map reference; `source` / `target` always carry
    # the canonical endpoint text (`:N` or the verbatim string).
    class Mechanism < Node
      # One electron-flow marker within a step.
      Flow = Struct.new(:source, :target, :source_map, :target_map, keyword_init: true)

      # A single step in the mechanism, identified by a label.
      Step = Struct.new(:label, :reaction, :flows, keyword_init: true)

      attr_accessor :steps, :spectators

      def initialize(steps: [], spectators: [])
        @steps = steps
        @spectators = spectators
      end

      def value_attributes
        { steps: steps, spectators: spectators }
      end

      def children
        []
      end

      def diagnostic_label
        "Mechanism(#{steps.length} steps)"
      end
    end
  end
end

# frozen_string_literal: true

module AsciiChem
  module Model
    # One half of an electrochemical cell (grammar v0.12.0): the
    # species on one side of the salt bridge, in author order, joined
    # by the phase boundary `|` — the electrode beside the electrolyte
    # (`Zn(s) | Zn^2+(aq)`). The species are molecules; the model
    # carries them as an ordered list.
    class HalfCell < Node
      attr_accessor :species

      def initialize(species:)
        @species = species
      end

      def value_attributes
        { species: species }
      end

      def children
        species
      end

      def to_s
        "HalfCell[#{species.join(' | ')}]"
      end
    end
  end
end

# frozen_string_literal: true

module AsciiChem
  module Model
    # The electrochemical cell (grammar v0.12.0): two half-cells joined
    # by the salt bridge `||`, the classic cell notation
    #
    #   Zn(s) | Zn^2+(aq) || Cu^2+(aq) | Cu(s)
    #
    # Each half-cell carries its electrode and electrolyte in author
    # order separated by the phase boundary `|` (see HalfCell). Cells
    # are not InChI-able and carry no element counts; the linter's
    # charge/element balance does not apply to them.
    class Cell < Node
      attr_accessor :left, :right

      def initialize(left:, right:)
        @left = left
        @right = right
      end

      def value_attributes
        { left: left, right: right }
      end

      def children
        [left, right]
      end

      def to_s
        "Cell[#{left} || #{right}]"
      end
    end
  end
end

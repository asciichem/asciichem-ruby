# frozen_string_literal: true

module AsciiChem
  module Model
    # The free electron (grammar v0.12.0): a first-class species in
    # half-reactions (`Fe^3+ + e^- -> Fe^2+`) and electrochemical cell
    # notation. The charge defaults to the canonical `e^-`; `e^+` is
    # the positive partner, and a leading coefficient carries the count
    # (`2e^-`). Electrons carry no atoms — they are not InChI-able and
    # never contribute element counts; they participate in charge
    # conservation only.
    class Electron < Node
      attr_accessor :coefficient, :charge

      def initialize(coefficient: nil, charge: '-')
        @coefficient = coefficient
        @charge = charge.nil? || charge.empty? ? '-' : charge
      end

      def value_attributes
        { coefficient: coefficient, charge: charge }
      end

      # The integer stoichiometric coefficient: the authored leading
      # number, or 1 when absent or not positive (same contract as
      # Molecule#stoichiometric_coefficient).
      def stoichiometric_coefficient
        own = coefficient&.to_i
        own&.positive? ? own : 1
      end

      # Signed charge of one electron: `-` → -1, `+` → +1.
      def charge_value
        charge.to_s.start_with?('+') ? 1 : -1
      end

      def to_s
        "Electron[#{coefficient}#{charge}]"
      end
    end
  end
end

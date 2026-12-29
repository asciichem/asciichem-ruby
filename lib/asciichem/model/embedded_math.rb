# frozen_string_literal: true

module AsciiChem
  module Model
    # A run of mathematics embedded in chemistry. Wraps a
    # `Plurimath::Math::Formula` so we never reinvent math typography.
    #
    # Source spelling: backtick-delimited, e.g. `` `K_c = [P]/[R]` ``.
    class EmbeddedMath < Node
      # Parse AsciiMath source through the Plurimath family. A source
      # the AsciiMath grammar refuses is an AsciiChem::ParseError —
      # never the raw Parslet::ParseFailed Plurimath raises internally
      # (nightly mutation fuzz: `` `K_c = P]/[R]` ``).
      def self.parse_math(source)
        Plurimath::Asciimath.new(source.to_s).to_formula
      rescue Parslet::ParseFailed => e
        raise AsciiChem::ParseError,
              "embedded math is not valid AsciiMath: #{source.to_s.inspect} (#{e.message})"
      end

      attr_accessor :formula, :source

      def initialize(formula:, source: nil)
        @formula = formula
        @source = source
      end

      def value_attributes
        { formula: formula, source: source }
      end

      def to_s
        "EmbeddedMath(#{source || formula.inspect})"
      end
    end
  end
end

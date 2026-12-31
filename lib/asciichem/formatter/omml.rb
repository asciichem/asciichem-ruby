# frozen_string_literal: true

module AsciiChem
  module Formatter
    # OMML (Office Math Markup Language) output for embedded math
    # (asciichem-ruby#350). OMML is math: every byte comes from the
    # Plurimath family's `to_omml` — this formatter only selects the
    # embedded-math nodes and joins their documents. Non-math nodes
    # reject with a FormatError (use MathML/Text/HTML for chemistry).
    class Omml < Base
      def render(node)
        case node
        when Model::EmbeddedMath
          embedded_math_omml(node)
        when Model::Formula
          formula_omml(node)
        else
          unsupported
        end
      end

      def visit_formula(formula)
        formula_omml(formula)
      end

      def visit_embedded_math(embedded)
        embedded_math_omml(embedded)
      end

      private

      def formula_omml(formula)
        formula.nodes.map do |node|
          next embedded_math_omml(node) if node.is_a?(Model::EmbeddedMath)

          unsupported
        end.join("\n")
      end

      def embedded_math_omml(embedded)
        embedded.formula.to_omml
      end

      def unsupported
        raise AsciiChem::FormatError,
              'omml output needs embedded math (backtick-delimited AsciiMath)'
      end
    end
  end
end

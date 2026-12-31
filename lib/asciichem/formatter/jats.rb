# frozen_string_literal: true

require "base64"
require "leptris"

module AsciiChem
  module Formatter
    # JATS-compatible inline output (asciichem-ruby#350). The whole
    # rendering is one well-formed XML element serialized through
    # leptris (the XML layer):
    #
    #   <alternatives xmlns:xlink="http://www.w3.org/1999/xlink">
    #     <math xmlns="http://www.w3.org/1998/Math/MathML">...</math>
    #     <inline-graphic xlink:href="data:image/svg+xml;base64,..."/>
    #   </alternatives>
    #
    # - `<math>` is the existing MathML rendering (identical to
    #   `to_mathml`; embedded math arrives through Plurimath).
    # - `<inline-graphic>` carries the deterministic SVG rendering
    #   (identical to `to_svg`) as a base64 data URI for structures;
    #   embedded-math-only nodes omit the graphic.
    # - A reaction (or cascade) is block-level: the output root is
    #   `<disp-formula>` wrapping the `<alternatives>`.
    # - Plain text (a Text node, or a formula of Text nodes only)
    #   renders as escaped text inside `<alternatives>`.
    class Jats < Base
      XLINK_NS = "http://www.w3.org/1999/xlink"
      SVG_DATA_URI = "data:image/svg+xml;base64,"

      def render(node)
        doc = Leptris::XML::Document.create
        if block_reaction?(node)
          root = doc.create_element("disp-formula")
          doc.root = root
          alternatives = build_alternatives(node, doc)
          root << alternatives
          doc.to_xml(no_decl: true)
        elsif text_only?(node)
          build_text_alternatives(node, doc)
        else
          root = doc.create_element("alternatives")
          doc.root = root
          root["xmlns:xlink"] = XLINK_NS if graphic?(node)
          add_math_and_graphic(root, node, doc)
          doc.to_xml(no_decl: true)
        end
      end

      private

      def block_reaction?(node)
        return true if node.is_a?(Model::Reaction) || node.is_a?(Model::ReactionCascade)
        return false unless node.is_a?(Model::Formula) && node.nodes.length == 1

        node.nodes.first.is_a?(Model::Reaction) || node.nodes.first.is_a?(Model::ReactionCascade)
      end

      def text_only?(node)
        return true if node.is_a?(Model::Text)
        return false unless node.is_a?(Model::Formula)

        !node.nodes.empty? && node.nodes.all?(Model::Text)
      end

      def graphic?(node)
        return false if node.is_a?(Model::EmbeddedMath)
        return !node.nodes.all? { |child| math_or_text?(child) } if node.is_a?(Model::Formula)

        true
      end

      def math_or_text?(child)
        child.is_a?(Model::EmbeddedMath) || child.is_a?(Model::Text)
      end

      def build_text_alternatives(node, doc)
        root = doc.create_element("alternatives")
        doc.root = root
        text = node.is_a?(Model::Text) ? node.content : node.nodes.map(&:content).join
        root << doc.create_text_node(text.to_s)
        doc.to_xml(no_decl: true)
      end

      def build_alternatives(node, doc)
        alternatives = doc.create_element("alternatives")
        alternatives["xmlns:xlink"] = XLINK_NS if graphic?(node)
        add_math_and_graphic(alternatives, node, doc)
        alternatives
      end

      def add_math_and_graphic(parent, node, doc)
        parent << leptris_mathml(node)
        return unless graphic?(node)

        graphic = doc.create_element("inline-graphic")
        graphic["xlink:href"] = SVG_DATA_URI + Base64.strict_encode64(Formatter.render(:svg, node))
        parent << graphic
      end

      def leptris_mathml(node)
        Leptris::XML.parse(Formatter.render(:mathml, node)).root
      end
    end
  end
end

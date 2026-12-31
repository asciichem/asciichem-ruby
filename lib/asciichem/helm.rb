# frozen_string_literal: true

module AsciiChem
  # HELM (Hierarchical Editing Language for Macromolecules) ingest and
  # egress edge (asciichem-ruby#353). HELM is an exchange notation, not
  # a native AsciiChem syntax: `Helm.parse` maps a minimal supported
  # subset to the native Peptide / NucleicAcid nodes, and `Helm.write`
  # emits the canonical HELM back.
  #
  # Supported subset:
  # - `PEPTIDE1{His.Ser.Gln}$$$$V2.0` — natural amino acids as
  #   three-letter codes or one-letter codes (`H.S.Q`), and `[dX]`
  #   D-residues (`[dA]` → Ala with modification `D`), in N→C order.
  # - `DNA1{d(A)P.d(G)P.d(C)P.d(T)P}$$$$V2.0` or `DNA1{A.G.C.T}` —
  #   the optional `P` after each `d(B)`, or bare base letters.
  # - `RNA1{R(A)P.R(U)P}$$$$V2.0` or `RNA1{A.U}`.
  #
  # Everything outside the native node (other chemistries, monomer
  # brackets, connections, caps, modifications) is rejected with a
  # positioned ParseError naming the offset.
  module Helm
    VERSION = "V2.0"
    HEADER = "$$$$"
    SUPPORTED_SECTIONS = %w[PEPTIDE1 DNA1 RNA1].freeze
    PEPTIDE_ONE_LETTER = Global.freeze({
      "A" => "Ala", "R" => "Arg", "N" => "Asn", "D" => "Asp", "C" => "Cys",
      "Q" => "Gln", "E" => "Glu", "G" => "Gly", "H" => "His", "I" => "Ile",
      "L" => "Leu", "K" => "Lys", "M" => "Met", "F" => "Phe", "P" => "Pro",
      "S" => "Ser", "T" => "Thr", "W" => "Trp", "Y" => "Tyr", "V" => "Val"
    })
    PEPTIDE_THREE_TO_ONE = Global.freeze(PEPTIDE_ONE_LETTER.invert)

    class << self
      # Parses a supported HELM string into a Formula holding one
      # Peptide or NucleicAcid node.
      def parse(source)
        Reader.new(source).parse
      end

      # Emits canonical HELM for a Peptide or NucleicAcid node (or a
      # Formula holding exactly one of them). Reversed direction,
      # terminal caps, and modifications have no minimal-HELM form and
      # raise FormatError; the model is never silently simplified.
      def write(input)
        Writer.new(input).write
      end
    end

    # Parses the supported HELM subset into native nodes. Every
    # rejection carries the source offset of the offending token.
    class Reader
      def initialize(source)
        @text = source.to_s
      end

      def parse
        header_index = @text.index(HEADER)
        raise_parse_error("missing the #{HEADER} version terminator", @text.length) unless header_index

        version_offset = header_index + HEADER.length
        version = @text[version_offset..].to_s.strip
        unless version == VERSION
          raise_parse_error(
            "unsupported HELM version #{version.inspect} (expected #{VERSION})", version_offset
          )
        end

        parse_section(@text[0...header_index])
      end

      private

      def parse_section(section)
        if section.include?("|") || section.include?("$")
          raise_parse_error(
            "only a single HELM polymer section is supported", section.index(/[|$]/)
          )
        end
        name_match = /\A([A-Za-z][A-Za-z0-9]*)\{/.match(section)
        unless name_match
          raise_parse_error(
            "malformed HELM polymer section #{section.inspect} " \
            "(expected PEPTIDE1{...}, DNA1{...}, or RNA1{...})", 0
          )
        end
        name = name_match[1]
        unless SUPPORTED_SECTIONS.include?(name)
          raise_parse_error(
            "unsupported HELM polymer #{name.inspect} (supported: #{SUPPORTED_SECTIONS.join(', ')})",
            0
          )
        end
        body_offset = name_match.end(0)
        closing = section.index("}", body_offset)
        raise_parse_error("malformed HELM polymer section: missing '}'", section.length) unless closing
        raise_parse_error("unexpected content after the HELM polymer body", closing + 1) if closing != section.length - 1

        payload = section[body_offset...-1]
        case name
        when "PEPTIDE1" then peptide_node(payload, body_offset)
        when "DNA1" then nucleic_node("DNA", payload, body_offset)
        when "RNA1" then nucleic_node("RNA", payload, body_offset)
        end
      end

      def peptide_node(payload, body_offset)
        residues = split_monomers(payload, body_offset, "peptide").map do |token, offset|
          parse_peptide_monomer(token, offset)
        end
        peptide = AsciiChem::Model::Peptide.new(
          direction: AsciiChem::Model::Peptide::DEFAULT_DIRECTION,
          residues: residues
        )
        AsciiChem::Model::Formula.new(nodes: [peptide])
      end

      def parse_peptide_monomer(token, offset)
        if (d_residue = /\A\[d([A-Z])\]\z/.match(token))
          code = PEPTIDE_ONE_LETTER[d_residue[1]]
          raise_parse_error("unknown D-residue #{token.inspect} in HELM peptide", offset) unless code

          return AsciiChem::Model::PeptideResidue.new(code: code, modification: "D")
        end
        if token.start_with?("[")
          raise_parse_error(
            "unsupported HELM peptide monomer #{token.inspect} " \
            "(only natural residues and [dX] D-residues are supported)", offset
          )
        end

        code = PEPTIDE_ONE_LETTER[token] || three_letter_residue(token, offset)
        AsciiChem::Model::PeptideResidue.new(code: code, modification: nil)
      end

      def three_letter_residue(token, offset)
        return token if AsciiChem::Model::Peptide::RESIDUE_CODES.include?(token)

        raise_parse_error(
          "unknown HELM peptide monomer #{token.inspect} " \
          "(expected a one-letter or three-letter natural amino-acid code)", offset
        )
      end

      def nucleic_node(kind, payload, body_offset)
        bases = split_monomers(payload, body_offset, "nucleic-acid").map do |token, offset|
          parse_nucleic_monomer(kind, token, offset)
        end
        node = AsciiChem::Model::NucleicAcid.new(
          kind: kind,
          direction: AsciiChem::Model::NucleicAcid::DEFAULT_DIRECTION,
          bases: bases
        )
        AsciiChem::Model::Formula.new(nodes: [node])
      end

      def parse_nucleic_monomer(kind, token, offset)
        match = /\A([dR])\(([ACGTU])\)P?\z/.match(token)
        if match
          expected = kind == "DNA" ? "d" : "R"
          if match[1] != expected
            raise_parse_error(
              "HELM #{kind}1 monomer #{token.inspect} uses the wrong sugar " \
              "(#{kind} uses #{expected}(BASE))", offset
            )
          end

          return nucleic_base(kind, match[2], token, offset)
        end
        return nucleic_base(kind, token, token, offset) if token.match?(/\A[ACGTU]\z/)

        raise_parse_error("unsupported HELM #{kind}1 monomer #{token.inspect}", offset)
      end

      def nucleic_base(kind, letter, token, offset)
        allowed = AsciiChem::Model::NucleicAcid::BASES[kind]
        return AsciiChem::Model::NucleicBase.new(code: letter, modification: nil) if allowed.include?(letter)

        if letter == AsciiChem::Model::NucleicAcid::OTHER_BASE[kind]
          raise_parse_error(
            "HELM #{kind}1 does not accept base #{letter} " \
            "(mixed alphabets: #{kind} accepts #{allowed.join(', ')})", offset
          )
        end
        raise_parse_error(
          "HELM #{kind}1 monomer #{token.inspect} is not allowed (allowed bases: #{allowed.join(', ')})",
          offset
        )
      end

      # Dot-separated monomer list with each token's absolute offset in
      # the source (the body offset is the payload start).
      def split_monomers(payload, body_offset, kind)
        raise_parse_error("HELM #{kind} polymer contains no monomers", body_offset) if payload.empty?

        tokens = []
        cursor = 0
        payload.split(".", -1).each do |raw|
          offset = body_offset + cursor
          raise_parse_error("empty HELM #{kind} monomer", offset) if raw.empty?
          raise_parse_error("whitespace is not allowed in a HELM #{kind} monomer", offset) if raw != raw.strip

          tokens << [raw, offset]
          cursor += raw.length + 1
        end
        tokens
      end

      def raise_parse_error(message, offset)
        raise AsciiChem::ParseError, "HELM parse error at offset #{offset}: #{message}"
      end
    end

    # Emits canonical HELM for a Peptide or NucleicAcid node.
    class Writer
      def initialize(input)
        @input = input
      end

      def write
        node = single_node
        case node
        when AsciiChem::Model::Peptide then peptide_helm(node)
        when AsciiChem::Model::NucleicAcid then nucleic_helm(node)
        else
          raise AsciiChem::FormatError,
                "HELM output supports a peptide or nucleic-acid node, got #{node.class}"
        end
      end

      private

      def single_node
        return @input unless @input.is_a?(AsciiChem::Model::Formula)

        nodes = @input.nodes
        unless nodes.length == 1
          raise AsciiChem::FormatError,
                "HELM output needs exactly one peptide or nucleic-acid node, got #{nodes.length} node(s)"
        end

        nodes.first
      end

      def peptide_helm(peptide)
        unless peptide.direction == AsciiChem::Model::Peptide::DEFAULT_DIRECTION
          raise AsciiChem::FormatError,
                "HELM output cannot express peptide direction #{peptide.direction.inspect} (only N->C)"
        end
        if peptide.n_cap || peptide.c_cap
          raise AsciiChem::FormatError,
                "HELM output cannot express peptide terminal caps " \
                "(N=#{peptide.n_cap.inspect}, C=#{peptide.c_cap.inspect})"
        end
        raise AsciiChem::FormatError, "HELM output needs at least one peptide residue" if peptide.residues.empty?

        letters = peptide.residues.map { |residue| peptide_letter(residue) }
        "PEPTIDE1{#{letters.join('.')}}#{HEADER}#{VERSION}"
      end

      def peptide_letter(residue)
        if residue.modification
          raise AsciiChem::FormatError,
                "HELM output cannot express peptide modification #{residue.modification.inspect} " \
                "on #{residue.code} (only unmodified natural residues)"
        end
        letter = PEPTIDE_THREE_TO_ONE[residue.code]
        unless letter
          raise AsciiChem::FormatError,
                "HELM output has no one-letter code for peptide residue #{residue.code.inspect}"
        end

        letter
      end

      def nucleic_helm(node)
        unless node.direction == AsciiChem::Model::NucleicAcid::DEFAULT_DIRECTION
          raise AsciiChem::FormatError,
                "HELM output cannot express nucleic-acid direction #{node.direction.inspect} (only 5->3)"
        end
        if node.n_cap || node.c_cap
          raise AsciiChem::FormatError,
                "HELM output cannot express nucleic-acid terminal caps " \
                "(N=#{node.n_cap.inspect}, C=#{node.c_cap.inspect})"
        end
        unless AsciiChem::Model::NucleicAcid::KINDS.include?(node.kind)
          raise AsciiChem::FormatError,
                "HELM output has no nucleic-acid kind #{node.kind.inspect} " \
                "(allowed: #{AsciiChem::Model::NucleicAcid::KINDS.join(', ')})"
        end
        raise AsciiChem::FormatError, "HELM output needs at least one nucleic-acid base" if node.bases.empty?

        monomers = node.bases.map { |base| nucleic_monomer_text(node.kind, base) }
        "#{node.kind}1{#{monomers.join('.')}}#{HEADER}#{VERSION}"
      end

      def nucleic_monomer_text(kind, base)
        if base.modification
          raise AsciiChem::FormatError,
                "HELM output cannot express nucleic-acid modification #{base.modification.inspect} " \
                "on base #{base.code}"
        end
        allowed = AsciiChem::Model::NucleicAcid::BASES[kind]
        unless allowed.include?(base.code)
          raise AsciiChem::FormatError,
                "HELM output cannot express base #{base.code.inspect} in a #{kind} sequence " \
                "(allowed: #{allowed.join(', ')})"
        end

        kind == "DNA" ? "d(#{base.code})P" : "R(#{base.code})P"
      end
    end
  end
end

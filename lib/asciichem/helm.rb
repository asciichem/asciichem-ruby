# frozen_string_literal: true

module AsciiChem
  # HELM (Hierarchical Editing Language for Macromolecules) ingest and
  # egress edge (asciichem-ruby#353, asciichem-ruby#374). HELM is an
  # exchange notation, not a native AsciiChem syntax: `Helm.parse` maps
  # the supported subset to the native Peptide / NucleicAcid nodes, and
  # `Helm.write` emits canonical HELM back.
  #
  # Supported subset:
  # - `PEPTIDE1{His.Ser.Gln}$$$$V2.0` — natural amino acids as
  #   three-letter codes or one-letter codes (`H.S.Q`, including `U`
  #   for Sec and `O` for Pyl); `[dX]` D-residues (`[dA]` → Ala with
  #   modification `D`); bracketed residue modifications
  #   `[Ac-Ala]`/`[Ala-NH2]` (prefix and suffix modifiers); and
  #   terminal caps `[N=Ac]`/`[C=NH2]` (plus the aliases `[ac]`/`[Ac]`
  #   at the N-terminus and `[am]`/`[NH2]` at the C-terminus).
  # - `DNA1{d(A)P.d(G)P.d(C)P.d(T)P}$$$$V2.0` or `DNA1{A.G.C.T}` —
  #   the optional `P` after each `d(B)`, or bare base letters; a
  #   modification is carried inside the sugar parentheses as
  #   `d(C(m6A))P` (bare `C(m6A)` also accepted); terminal caps as
  #   `[N=OH]` / `[C=OH]`.
  # - `RNA1{R(A)P.R(U)P}$$$$V2.0` or `RNA1{A.U}`.
  #
  # Sequences are always written in chemical order (N→C for peptides,
  # 5'→3' for nucleic acids): a reversed AsciiChem direction is emitted
  # in chemical order, and ingest always produces the default direction
  # (`N->C` / `5->3`). Everything outside the supported subset (other
  # chemistries, connection sections) is rejected with a positioned
  # ParseError naming the offset.
  module Helm
    VERSION = "V2.0"
    HEADER = "$$$$"
    SUPPORTED_SECTIONS = %w[PEPTIDE1 DNA1 RNA1].freeze
    PEPTIDE_ONE_LETTER = Global.freeze(AsciiChem::Model::Peptide::ONE_LETTER_CODES)
    PEPTIDE_THREE_TO_ONE = Global.freeze(PEPTIDE_ONE_LETTER.invert)
    CAP_PATTERN = /\A\[([NC])=([^\[\]\s]+)\]\z/
    BRACKET_MODIFICATION_PATTERN = /\A\[([A-Za-z0-9]+)-([A-Za-z0-9]+)\]\z/

    class << self
      # Parses a supported HELM string into a Formula holding one
      # Peptide or NucleicAcid node.
      def parse(source)
        Reader.new(source).parse
      end

      # Emits canonical HELM for a Peptide or NucleicAcid node (or a
      # Formula holding exactly one of them). Sequences are emitted in
      # chemical order, so reversed directions are expressed by
      # reversing the monomer order; modifications and terminal caps
      # have a documented bracket form.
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
        tokens = split_monomers(payload, body_offset, "peptide")
        n_cap = nil
        c_cap = nil
        residues = []
        tokens.each_with_index do |(token, offset), index|
          cap = generic_cap(token, offset, tokens.length, index, "peptide") ||
                alias_cap(token, offset, tokens.length, index)
          if cap
            side, value = cap
            if side == "N"
              n_cap = value
            else
              c_cap = value
            end
          else
            residues << parse_peptide_monomer(token, offset)
          end
        end
        raise_parse_error("HELM peptide polymer contains no residues", body_offset) if residues.empty?

        peptide = AsciiChem::Model::Peptide.new(
          direction: AsciiChem::Model::Peptide::DEFAULT_DIRECTION,
          n_cap: n_cap,
          c_cap: c_cap,
          residues: residues
        )
        AsciiChem::Model::Formula.new(nodes: [peptide])
      end

      # Generic terminal cap token `[N=...]` / `[C=...]`. Only the first
      # token may be an N cap and only the last a C cap.
      def generic_cap(token, offset, token_count, index, kind)
        match = CAP_PATTERN.match(token)
        return nil unless match

        side = match[1]
        if side == "N" && index.positive?
          raise_parse_error(
            "HELM #{kind} N-terminal cap #{token.inspect} must be the first monomer", offset
          )
        end
        if side == "C" && index != token_count - 1
          raise_parse_error(
            "HELM #{kind} C-terminal cap #{token.inspect} must be the last monomer", offset
          )
        end
        [side, match[2]]
      end

      # Pistoia-style cap aliases: `[ac]`/`[Ac]` as the first monomer is
      # an N-terminal Ac cap, `[am]`/`[NH2]` as the last is a C-terminal
      # NH2 cap.
      def alias_cap(token, offset, token_count, index)
        case token
        when "[ac]", "[Ac]"
          unless index.zero?
            raise_parse_error(
              "HELM peptide N-terminal cap #{token.inspect} must be the first monomer", offset
            )
          end
          %w[N Ac]
        when "[am]", "[NH2]"
          unless index == token_count - 1
            raise_parse_error(
              "HELM peptide C-terminal cap #{token.inspect} must be the last monomer", offset
            )
          end
          %w[C NH2]
        end
      end

      def parse_peptide_monomer(token, offset)
        if (d_residue = /\A\[d([A-Z])\]\z/.match(token))
          code = PEPTIDE_ONE_LETTER[d_residue[1]]
          raise_parse_error("unknown D-residue #{token.inspect} in HELM peptide", offset) unless code

          return AsciiChem::Model::PeptideResidue.new(code: code, modification: "D")
        end
        return bracket_modified_residue(token, offset) if token.start_with?("[")

        code = PEPTIDE_ONE_LETTER[token] || three_letter_residue(token, offset)
        AsciiChem::Model::PeptideResidue.new(code: code, modification: nil)
      end

      # Bracketed residue modifications in canonical label form:
      # `[Ac-Ala]`, `[Boc-Gly]`, `[Ala-NH2]`, `[Ser-OH]`.
      def bracket_modified_residue(token, offset)
        match = BRACKET_MODIFICATION_PATTERN.match(token)
        if match
          first = match[1]
          second = match[2]
          if AsciiChem::Model::Peptide::PREFIX_MODIFIERS.include?(first) &&
             AsciiChem::Model::Peptide::RESIDUE_CODES.include?(second)
            return AsciiChem::Model::PeptideResidue.new(code: second, modification: first)
          end
          if AsciiChem::Model::Peptide::RESIDUE_CODES.include?(first) &&
             AsciiChem::Model::Peptide::SUFFIX_MODIFIERS.include?(second)
            return AsciiChem::Model::PeptideResidue.new(code: first, modification: second)
          end
        end

        raise_parse_error(
          "unsupported HELM peptide monomer #{token.inspect} " \
          "(only natural residues, [dX] D-residues, bracketed modifications " \
          "such as [Ac-Ala] or [Ala-NH2], and terminal caps are supported)", offset
        )
      end

      def three_letter_residue(token, offset)
        return token if AsciiChem::Model::Peptide::RESIDUE_CODES.include?(token)

        raise_parse_error(
          "unknown HELM peptide monomer #{token.inspect} " \
          "(expected a one-letter or three-letter natural amino-acid code)", offset
        )
      end

      def nucleic_node(kind, payload, body_offset)
        tokens = split_monomers(payload, body_offset, "nucleic-acid")
        n_cap = nil
        c_cap = nil
        bases = []
        tokens.each_with_index do |(token, offset), index|
          if (cap = generic_cap(token, offset, tokens.length, index, "nucleic-acid"))
            side, value = cap
            if side == "N"
              n_cap = value
            else
              c_cap = value
            end
          else
            bases << parse_nucleic_monomer(kind, token, offset)
          end
        end
        raise_parse_error("HELM nucleic-acid polymer contains no monomers", body_offset) if bases.empty?

        node = AsciiChem::Model::NucleicAcid.new(
          kind: kind,
          direction: AsciiChem::Model::NucleicAcid::DEFAULT_DIRECTION,
          n_cap: n_cap,
          c_cap: c_cap,
          bases: bases
        )
        AsciiChem::Model::Formula.new(nodes: [node])
      end

      def parse_nucleic_monomer(kind, token, offset)
        match = /\A([dR])\(([ACGTU])(?:\(([^()]+)\))?\)P?\z/.match(token)
        if match
          expected = kind == "DNA" ? "d" : "R"
          if match[1] != expected
            raise_parse_error(
              "HELM #{kind}1 monomer #{token.inspect} uses the wrong sugar " \
              "(#{kind} uses #{expected}(BASE))", offset
            )
          end

          return nucleic_base(kind, match[2], match[3], token, offset)
        end
        bare = /\A([ACGTU])(?:\(([^()]+)\))?\z/.match(token)
        return nucleic_base(kind, bare[1], bare[2], token, offset) if bare

        raise_parse_error("unsupported HELM #{kind}1 monomer #{token.inspect}", offset)
      end

      def nucleic_base(kind, letter, modification, token, offset)
        if modification && modification.match?(/\s/)
          raise_parse_error(
            "HELM #{kind}1 base modification #{modification.inspect} must not contain whitespace",
            offset
          )
        end
        allowed = AsciiChem::Model::NucleicAcid::BASES[kind]
        unless allowed.include?(letter)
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

        AsciiChem::Model::NucleicBase.new(code: letter, modification: modification)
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
        raise AsciiChem::FormatError, "HELM output needs at least one peptide residue" if peptide.residues.empty?

        tokens = []
        tokens << cap_token("N", peptide.n_cap) if peptide.n_cap
        peptide.n_to_c_residues.each do |residue|
          tokens << peptide_monomer_text(residue)
        end
        tokens << cap_token("C", peptide.c_cap) if peptide.c_cap
        "PEPTIDE1{#{tokens.join('.')}}#{HEADER}#{VERSION}"
      end

      def peptide_monomer_text(residue)
        modification = residue.modification
        letter = PEPTIDE_THREE_TO_ONE[residue.code]
        if modification.nil? || modification.empty?
          unless letter
            raise AsciiChem::FormatError,
                  "HELM output has no one-letter code for peptide residue #{residue.code.inspect}"
          end

          return letter
        end

        if modification == "D"
          unless letter
            raise AsciiChem::FormatError,
                  "HELM output has no one-letter code for peptide residue #{residue.code.inspect}"
          end

          return "[d#{letter}]"
        end

        return "[#{modification}-#{residue.code}]" if AsciiChem::Model::Peptide::PREFIX_MODIFIERS.include?(modification)

        return "[#{residue.code}-#{modification}]" if AsciiChem::Model::Peptide::SUFFIX_MODIFIERS.include?(modification)

        raise AsciiChem::FormatError,
              "HELM output cannot express peptide modification #{modification.inspect} on #{residue.code}"
      end

      def nucleic_helm(node)
        unless AsciiChem::Model::NucleicAcid::KINDS.include?(node.kind)
          raise AsciiChem::FormatError,
                "HELM output has no nucleic-acid kind #{node.kind.inspect} " \
                "(allowed: #{AsciiChem::Model::NucleicAcid::KINDS.join(', ')})"
        end
        raise AsciiChem::FormatError, "HELM output needs at least one nucleic-acid base" if node.bases.empty?

        tokens = []
        tokens << cap_token("N", node.n_cap) if node.n_cap
        node.five_to_three_bases.each do |base|
          tokens << nucleic_monomer_text(node.kind, base)
        end
        tokens << cap_token("C", node.c_cap) if node.c_cap
        "#{node.kind}1{#{tokens.join('.')}}#{HEADER}#{VERSION}"
      end

      def nucleic_monomer_text(kind, base)
        allowed = AsciiChem::Model::NucleicAcid::BASES[kind]
        unless allowed.include?(base.code)
          raise AsciiChem::FormatError,
                "HELM output cannot express base #{base.code.inspect} in a #{kind} sequence " \
                "(allowed: #{allowed.join(', ')})"
        end

        modification = base.modification
        if modification && (modification.include?("(") || modification.include?(")") ||
                            modification.match?(/\s/) || modification.include?("."))
          raise AsciiChem::FormatError,
                "HELM output cannot express nucleic-acid modification #{modification.inspect} on base #{base.code}"
        end

        monomer = "#{base.code}(#{modification})" if modification && !modification.empty?
        monomer ||= base.code
        sugar = kind == "DNA" ? "d" : "R"
        "#{sugar}(#{monomer})P"
      end

      def cap_token(side, value)
        if value.to_s.empty? || value.to_s.match?(/[\s\[\]]/)
          raise AsciiChem::FormatError,
                "HELM output cannot express terminal cap #{value.inspect}"
        end

        "[#{side}=#{value}]"
      end
    end
  end
end

# frozen_string_literal: true

module AsciiChem
  module Model
    # One base of a NucleicAcid sequence: a one-letter code (A, C, G, T
    # or U) plus an optional modified-nucleoside modifier (`m6A`, `5mC`).
    NucleicBase = Struct.new(:code, :modification, keyword_init: true)

    # A nucleic-acid sequence (asciichem-ruby#353): DNA (A C G T) or
    # RNA (A C G U), in 5->3 or 3->5 direction, with optional terminal
    # caps and per-base modifications.
    #
    # Syntax:
    #   nucleic[DNA](direction=5->3){A-G-C-T}
    #   nucleic[RNA](direction=5->3,N=OH,C=OH){A-U-G-C}
    #   nucleic[siRNA](direction=5->3){A-U-G-C(m6A)-A}
    #
    # `bases` stays in authored order; `direction` says which way the
    # written sequence reads (`3->5` reverses the chemical 5'→3' order
    # the renderers typeset). `kind` is the alphabet: explicit in the
    # wire form, inferred from the name/bases by the grammar.
    class NucleicAcid < Node
      KINDS = %w[DNA RNA].freeze
      DIRECTIONS = %w[5->3 3->5].freeze
      DEFAULT_DIRECTION = "5->3"
      BASES = Global.freeze({
        "DNA" => %w[A C G T],
        "RNA" => %w[A C G U]
      })
      # The base that belongs to the other alphabet — the mixed-alphabet
      # rejection names it (`T` in RNA, `U` in DNA).
      OTHER_BASE = Global.freeze({ "DNA" => "U", "RNA" => "T" })

      attr_accessor :name, :kind, :direction, :n_cap, :c_cap, :bases

      def initialize(name: nil, kind: "DNA", direction: DEFAULT_DIRECTION,
                     n_cap: nil, c_cap: nil, bases: [])
        @name = name
        @kind = kind || "DNA"
        @direction = direction || DEFAULT_DIRECTION
        @n_cap = n_cap
        @c_cap = c_cap
        @bases = bases || []
      end

      def value_attributes
        { name: name, kind: kind, direction: direction,
          n_cap: n_cap, c_cap: c_cap, bases: bases }
      end

      def children
        []
      end

      def diagnostic_label
        "NucleicAcid(#{name || 'unnamed'})"
      end

      # Bases in chemical 5'→3' order: the authored list reads in the
      # declared direction, so `3->5` reverses it.
      def five_to_three_bases
        direction == "3->5" ? bases.reverse : bases
      end

      # Sequence typography tokens in 5'→3' order: the 5'-terminal cap,
      # the base labels, and the 3'-terminal cap.
      def sequence_tokens
        tokens = []
        tokens << n_cap if n_cap
        five_to_three_bases.each { |base| tokens << self.class.base_label(base) }
        tokens << c_cap if c_cap
        tokens
      end

      # Canonical label of one base: `A` or `C(m6A)`.
      def self.base_label(base)
        mod = base.modification
        mod.nil? || mod.empty? ? base.code.to_s : "#{base.code}(#{mod})"
      end

      def self.base_allowed?(kind, code)
        Array(BASES[kind]).include?(code)
      end

      # Infers the alphabet kind from the node name, then the bases:
      # a name containing `RNA` is RNA, one containing `DNA` is DNA;
      # otherwise `T` alone means DNA, `U` alone means RNA, and an
      # ambiguous sequence defaults to DNA.
      def self.infer_kind(name, codes)
        upcase_name = name.to_s.upcase
        return "RNA" if upcase_name.include?("RNA")
        return "DNA" if upcase_name.include?("DNA")

        has_t = codes.include?("T")
        has_u = codes.include?("U")
        return "DNA" if has_t && !has_u
        return "RNA" if has_u && !has_t

        "DNA"
      end
    end
  end
end

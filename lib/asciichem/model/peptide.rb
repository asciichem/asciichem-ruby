# frozen_string_literal: true

module AsciiChem
  module Model
    # One amino-acid residue of a Peptide: a three-letter IUPAC code
    # plus an optional modification prefix/suffix (`D`, `Ac`, `NH2`).
    PeptideResidue = Struct.new(:code, :modification, keyword_init: true)

    # A peptide sequence in N to C direction (asciichem-ruby#353).
    #
    # Syntax:
    #   peptide[glucagon](direction=N->C){His-Ser-Gln}
    #   peptide[d-Ala-d-Ala](direction=N->C,N=H,C=OH){D-Ala-D-Ala}
    #
    # `residues` stays in authored order; `direction` says which way
    # the written sequence reads (`C->N` reverses the chemical N→C
    # order the renderers typeset).
    class Peptide < Node
      DIRECTIONS = %w[N->C C->N].freeze
      DEFAULT_DIRECTION = "N->C"
      # Three-letter IUPAC residue symbols: the 20 standard amino
      # acids plus selenocysteine (Sec) and pyrrolysine (Pyl).
      RESIDUE_CODES = %w[
        Ala Arg Asn Asp Cys Gln Glu Gly His Ile Leu Lys Met Phe Pro Ser Thr Trp Tyr Val Sec Pyl
      ].freeze
      # One-letter residue shorthand accepted by the parser (mapped to
      # the three-letter canonical code): the 20 standard amino acids
      # plus selenocysteine (U) and pyrrolysine (O).
      ONE_LETTER_CODES = Global.freeze({
        "A" => "Ala", "R" => "Arg", "N" => "Asn", "D" => "Asp", "C" => "Cys",
        "Q" => "Gln", "E" => "Glu", "G" => "Gly", "H" => "His", "I" => "Ile",
        "L" => "Leu", "K" => "Lys", "M" => "Met", "F" => "Phe", "P" => "Pro",
        "S" => "Ser", "T" => "Thr", "W" => "Trp", "Y" => "Tyr", "V" => "Val",
        "U" => "Sec", "O" => "Pyl"
      })
      # Modifiers written after the residue (`Ala-NH2`); every other
      # modifier is a prefix (`D-Ala`, `Ac-Ala`, `Boc-Ala`, `Fmoc-Ala`).
      SUFFIX_MODIFIERS = %w[NH2 OH].freeze
      PREFIX_MODIFIERS = %w[D L Ac Boc Fmoc].freeze

      attr_accessor :name, :direction, :n_cap, :c_cap, :residues

      def initialize(name: nil, direction: DEFAULT_DIRECTION, n_cap: nil, c_cap: nil, residues: [])
        @name = name
        @direction = direction || DEFAULT_DIRECTION
        @n_cap = n_cap
        @c_cap = c_cap
        @residues = residues || []
      end

      def value_attributes
        { name: name, direction: direction, n_cap: n_cap, c_cap: c_cap, residues: residues }
      end

      def children
        []
      end

      def diagnostic_label
        "Peptide(#{name || 'unnamed'})"
      end

      # Residues in chemical N→C order: the authored list reads in the
      # declared direction, so `C->N` reverses it.
      def n_to_c_residues
        direction == "C->N" ? residues.reverse : residues
      end

      # Sequence typography tokens in N→C order: the N-terminal cap,
      # the residue labels, and the C-terminal cap.
      def sequence_tokens
        tokens = []
        tokens << n_cap if n_cap
        n_to_c_residues.each { |residue| tokens << self.class.residue_label(residue) }
        tokens << c_cap if c_cap
        tokens
      end

      # Canonical label of one residue: prefix modifiers render as
      # `mod-code` (`D-Ala`) and suffix modifiers as `code-mod`
      # (`Ala-NH2`). Single source of truth for the canonical Text
      # form and the renderers.
      def self.residue_label(residue)
        mod = residue.modification
        return residue.code.to_s if mod.nil? || mod.empty?

        SUFFIX_MODIFIERS.include?(mod) ? "#{residue.code}-#{mod}" : "#{mod}-#{residue.code}"
      end
    end
  end
end

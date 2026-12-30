# frozen_string_literal: true

module AsciiChem
  # Molfile (CTfile V2000) ingestion and emission (TODO.v2 09;
  # TODO.impl 57). Molfile is the highest-fidelity structure path:
  # atom coordinates are preserved on the model (x2/y2/z2), charges
  # via the CHG property block, isotopes via mass difference or the
  # ISO block, bond stereo codes 1/6 map to wedge/hash bonds.
  module Molfile
    autoload :Parser, "asciichem/molfile/parser"
    autoload :Writer, "asciichem/molfile/writer"
    autoload :FlatParity, "asciichem/molfile/flat_parity"

    # V2000 atom-block valence column: 0 leaves the valence unstated,
    # 15 states zero, and 14 is the format's maximum.
    ZERO_VALENCE = 15
    MAX_VALENCE = 14

    class << self
      # Parses a V2000 molfile into a Model::Molecule.
      def parse(text)
        Limits.check!(text, nesting: false)
        Parser.new(text).parse
      end

      # Emits a V2000 molfile. Uses authored x2/y2 coordinates;
      # computes a 2D layout otherwise.
      def write(molecule, name: nil, layout: true)
        Writer.new(molecule, name: name, layout: layout).write
      end
    end
  end
end

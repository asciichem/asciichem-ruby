# frozen_string_literal: true

module AsciiChem
  # Multi-record SDF (Structure-Data File): `$$$$`-delimited V2000
  # molfile records (#348). Each record parses through the molfile
  # reader into its own Model::Formula; the writer appends each
  # record's V2000 molblock and the `$$$$` delimiter.
  module Sdf
    DELIMITER = '$$$$'

    class << self
      # Parses an SDF source into an array of Model::Formula — one per
      # `$$$$`-delimited record, each holding the record's Molecule.
      # Records that are blank are skipped; a final record without a
      # trailing delimiter is still parsed.
      def parse(source)
        Limits.check!(source, nesting: false)
        records(source).map do |record|
          Model::Formula.new(nodes: [Molfile.parse(record)])
        end
      end

      # Emits SDF records for a Molecule, a Formula of molecules, or
      # an array of either. Each record is the molblock followed by
      # the `$$$$` delimiter line.
      def write(input)
        entries = input.is_a?(Array) ? input : [input]
        raise ParseError, 'SDF needs at least one structure' if entries.empty?

        entries.map { |entry| record(entry) }.join
      end

      private

      def records(source)
        current = []
        out = []
        source.gsub("\r\n", "\n").split("\n", -1).each do |line|
          if line.strip == DELIMITER
            flush(current, out)
            current = []
          else
            current << line
          end
        end
        flush(current, out)
        out
      end

      def flush(lines, out)
        return if lines.all? { |line| line.strip.empty? }

        out << "#{lines.join("\n")}\n"
      end

      def record(entry)
        structure =
          case entry
          when Model::Formula
            raise ParseError, 'SDF record must contain molecules only' unless entry.nodes.all?(Model::Molecule)

            entry
          when Model::Molecule then entry
          else
            raise ParseError,
                  "#{entry.class} has no SDF form (molecules and formulas of molecules only)"
          end
        block = Molfile.write(structure)
        block.end_with?("\n") ? "#{block}#{DELIMITER}\n" : "#{block}\n#{DELIMITER}\n"
      end
    end
  end
end

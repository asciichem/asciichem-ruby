# frozen_string_literal: true

module AsciiChem
  # XYZ coordinate files (#348): a record is an atom-count line, a
  # comment line, and one `Element x y z` line per atom. Multiple
  # records concatenate. The reader carries the atoms (with x2/y2/z2
  # coordinates, no bonds) into a Model::Formula; the writer emits
  # the model's coordinates, one record per molecule.
  #
  # The comment line is not part of the semantic model: the reader
  # consumes it, and the writer emits the caller's `comment` (empty
  # by default) so canonical output is deterministic.
  module Xyz
    class << self
      # Parses one or more XYZ records into an array of Model::Formula
      # (one per record; each holds a Molecule whose atoms carry
      # x2/y2/z2 coordinates).
      def parse(source)
        Limits.check!(source, nesting: false)
        lines = source.gsub("\r\n", "\n").split("\n")
        records = []
        index = 0
        while index < lines.length
          if lines[index].strip.empty?
            index += 1
            next
          end
          index = parse_record(lines, index, records)
        end
        records
      end

      # Emits XYZ for a Molecule, a Formula holding one Molecule, or
      # an array of either. Atoms without coordinates write the
      # origin; each coordinate is written with six decimals.
      def write(input, comment: nil)
        entries = input.is_a?(Array) ? input : [input]
        raise ParseError, 'XYZ needs at least one structure' if entries.empty?

        entries.map { |entry| record(entry, comment) }.join
      end

      private

      def parse_record(lines, start, records)
        count_line = lines[start].strip
        unless count_line.match?(/\A\d+\z/)
          raise ParseError,
                "XYZ line #{start + 1}: atom count must be an integer, got #{lines[start].inspect}"
        end
        count = count_line.to_i
        comment = lines[start + 1]
        raise ParseError, "XYZ record at line #{start + 1} is missing its comment line" if comment.nil?

        atoms = (0...count).map do |offset|
          line = lines[start + 2 + offset]
          raise ParseError, "XYZ record at line #{start + 1}: expected #{count} atom lines" if line.nil?

          parse_atom(line, start + 3 + offset)
        end
        records << Model::Formula.new(nodes: [Model::Molecule.new(nodes: atoms)])
        start + 2 + count
      end

      def parse_atom(line, line_number)
        parts = line.split
        unless parts.length >= 4
          raise ParseError,
                "XYZ line #{line_number}: expected 'Element x y z', got #{line.inspect}"
        end
        element = parts[0]
        raise ParseError, "XYZ line #{line_number}: invalid element symbol #{element.inspect}" unless element.match?(/\A[A-Z][a-z]?\z/)

        coords = parts[1, 3].map { |token| coordinate(token, line_number) }
        Model::Atom.new(element: element, x2: coords[0], y2: coords[1], z2: coords[2])
      end

      def coordinate(token, line_number)
        Float(token)
      rescue ArgumentError, TypeError
        raise ParseError, "XYZ line #{line_number}: #{token.inspect} is not a number"
      end

      def record(entry, comment)
        molecule =
          case entry
          when Model::Formula
            raise ParseError, 'XYZ record must be a single molecule' unless entry.nodes.length == 1 && entry.nodes.first.is_a?(Model::Molecule)

            entry.nodes.first
          when Model::Molecule then entry
          else
            raise ParseError,
                  "#{entry.class} has no XYZ form (molecules and single-molecule formulas only)"
          end
        atoms = collect_atoms(molecule)
        raise ParseError, 'XYZ record has no atoms' if atoms.empty?

        lines = [atoms.length.to_s, comment.to_s]
        atoms.each do |atom|
          lines << format('%<element>s %<x>.6f %<y>.6f %<z>.6f',
                          element: atom.element, x: coord(atom.x2),
                          y: coord(atom.y2), z: coord(atom.z2))
        end
        "#{lines.join("\n")}\n"
      end

      def collect_atoms(node)
        node.nodes.each_with_object([]) do |child, memo|
          case child
          when Model::Atom then memo << child
          when Model::Group, Model::Molecule then memo.concat(collect_atoms(child))
          end
        end
      end

      def coord(value)
        number = value.to_f
        return 0.0 if number.zero?

        number
      end
    end
  end
end

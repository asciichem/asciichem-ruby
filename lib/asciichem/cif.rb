# frozen_string_literal: true

module AsciiChem
  # CIF (IUCr Crystallographic Information File) ingestion and emission
  # for the crystal model (asciichem-ruby#346).
  #
  #   AsciiChem::Cif.parse(source)   # => Model::Formula (one Crystal per data block)
  #   AsciiChem::Cif.write(crystal)  # => String (minimal valid CIF)
  module Cif
    Token = Struct.new(:value, :line, keyword_init: true)

    Block = Struct.new(:name, :line, :tags, :loops, keyword_init: true)

    NUMBER = /\A[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?\z/

    CELL_TAGS = {
      a: '_cell_length_a',
      b: '_cell_length_b',
      c: '_cell_length_c',
      alpha: '_cell_angle_alpha',
      beta: '_cell_angle_beta',
      gamma: '_cell_angle_gamma'
    }.freeze

    SPACE_GROUP_TAGS = %w[
      _symmetry_space_group_name_h-m
      _space_group_name_h-m_alt
      _space_group_it_number
      _symmetry_int_tables_number
    ].freeze

    module_function

    # Ruby's Float#to_s shortest-round-trip spelling, with integral
    # values written without a trailing ".0" (0.5 -> "0.5", 90.0 -> "90").
    def format_number(value)
      value == value.to_i ? value.to_i.to_s : value.to_s
    end

    def strip_uncertainty(raw)
      raw.to_s.strip.sub(/\(\d+\)\z/, '')
    end

    class << self
      def parse(source)
        Parser.new(source).parse
      end

      # +node+ is a Crystal or a Formula containing crystal nodes.
      # Returns one CIF data block per crystal, joined by a newline.
      def write(node)
        crystals = case node
                   when Model::Crystal then [node]
                   when Model::Formula then node.nodes.grep(Model::Crystal)
                   else []
                   end
        raise ParseError, 'CIF output needs a crystal' if crystals.empty?

        crystals.map { |crystal| Writer.new(crystal).write }.join("\n")
      end
    end

    # Tokenizes CIF 1.1 into positioned tokens: `#` comments (outside
    # quotes/text fields), single/double-quoted values (the closing
    # quote must be followed by whitespace or end of line), and `;`
    # text fields starting at column 1.
    class Tokenizer
      def initialize(source)
        @source = source.to_s
        @tokens = []
      end

      def tokenize
        lines = @source.lines
        index = 0
        while index < lines.length
          line = lines[index]
          line_number = index + 1
          if line.start_with?(';')
            text, index = read_text_field(lines, index)
            @tokens << Token.new(value: text, line: line_number)
            next
          end
          scan_line(line, line_number)
          index += 1
        end
        @tokens
      end

      private

      def read_text_field(lines, start)
        start_line = start + 1
        index = start + 1
        body = []
        while index < lines.length && !lines[index].start_with?(';')
          body << lines[index].chomp
          index += 1
        end
        raise ParseError, "CIF unterminated text field starting at line #{start_line}" if index >= lines.length

        [body.join("\n"), index + 1]
      end

      def scan_line(line, line_number)
        position = 0
        length = line.length
        while position < length
          char = line[position]
          if [' ', "\t", "\r", "\n"].include?(char)
            position += 1
          elsif char == '#'
            break
          elsif ["'", '"'].include?(char)
            value, position = read_quoted(line, position, line_number)
            @tokens << Token.new(value: value, line: line_number)
          else
            start = position
            position += 1
            position += 1 while position < length && !whitespace?(line[position])
            @tokens << Token.new(value: line[start...position], line: line_number)
          end
        end
      end

      def read_quoted(line, start, line_number)
        quote = line[start]
        position = start + 1
        while position < line.length
          if line[position] == quote &&
             (position + 1 >= line.length || whitespace?(line[position + 1]))
            return [line[(start + 1)...position], position + 1]
          end

          position += 1
        end
        raise ParseError, "CIF unterminated quoted value at line #{line_number}"
      end

      def whitespace?(char)
        [' ', "\t", "\r", "\n"].include?(char)
      end
    end

    # Line-oriented CIF structure reader: data blocks, tag/value pairs,
    # and loop_ tables. Non-atom-site loops (symmetry operations,
    # geometry tables) are skipped; atom_site loops build the crystal's
    # asymmetric-unit atoms.
    class Parser
      def initialize(source)
        @tokens = Tokenizer.new(source).tokenize
        @index = 0
      end

      def parse
        blocks = []
        current = nil
        while (token = take)
          value = token.value
          if data_block?(value)
            blocks << current if current
            current = Block.new(name: value[5..], line: token.line,
                                tags: {}, loops: [])
          elsif value == 'loop_'
            require_block(current, token)
            parse_loop(current, token)
          elsif value.start_with?('_')
            require_block(current, token)
            store_tag(current, token)
          elsif value == 'stop_'
            next
          elsif value.start_with?('save_') || value == 'global_'
            raise ParseError,
                  "unsupported CIF construct #{value.inspect} (line #{token.line})"
          else
            raise ParseError,
                  "unexpected CIF token #{value.inspect} (line #{token.line})"
          end
        end
        blocks << current if current
        raise ParseError, 'CIF has no data_ block' if blocks.empty?

        Model::Formula.new(nodes: blocks.map { |block| build_crystal(block) })
      end

      private

      def take
        token = @tokens[@index]
        @index += 1 if token
        token
      end

      def peek
        @tokens[@index]
      end

      def data_block?(value)
        value.start_with?('data_')
      end

      def reserved?(value)
        value.start_with?('_', 'data_', 'save_') ||
          value == 'loop_' || value == 'stop_' || value == 'global_'
      end

      def require_block(block, token)
        return if block

        raise ParseError,
              "CIF #{token.value == 'loop_' ? 'loop_' : 'tag'} outside a data_ block (line #{token.line})"
      end

      def store_tag(block, token)
        value_token = take
        raise ParseError, "CIF tag #{token.value} has no value (line #{token.line})" if value_token.nil? || reserved?(value_token.value)

        block.tags[token.value.downcase] = value_token
      end

      def parse_loop(block, loop_token)
        columns = []
        while (token = peek) && token.value.start_with?('_')
          columns << take
        end
        raise ParseError, "CIF loop_ has no columns (line #{loop_token.line})" if columns.empty?

        values = []
        while (token = peek) && !reserved?(token.value)
          values << take
        end
        if (values.length % columns.length) != 0
          raise ParseError,
                "CIF loop columns (#{columns.length}) do not divide " \
                "#{values.length} values (line #{loop_token.line})"
        end
        rows = values.each_slice(columns.length).map do |slice|
          columns.each_with_index.to_h do |column, index|
            [column.value.downcase, slice[index]]
          end
        end
        block.loops << { tags: columns.map { |column| column.value.downcase },
                         rows: rows, line: loop_token.line }
      end

      def build_crystal(block)
        values = {}
        CELL_TAGS.each do |attribute, tag|
          token = block.tags[tag]
          values[attribute] = number_string(token, attribute.to_s) if token
        end
        spacegroup = spacegroup_value(block.tags)
        atoms = block.loops.flat_map do |information|
          next [] unless information[:tags].any? { |tag| tag.start_with?('_atom_site_') }

          parse_atom_loop(information)
        end
        if values.values.compact.empty? && spacegroup.nil? && atoms.empty?
          raise ParseError,
                "CIF data block #{block.name.inspect} has no cell parameters or atom sites (line #{block.line})"
        end

        Model::Crystal.new(
          name: block.name.to_s.empty? ? nil : block.name,
          **values,
          spacegroup: spacegroup,
          atoms: atoms
        )
      end

      def spacegroup_value(tags)
        token = SPACE_GROUP_TAGS.lazy.map { |tag| tags[tag] }.find(&:itself)
        return nil unless token

        text = token.value.strip
        text.empty? ? nil : text
      end

      def parse_atom_loop(information)
        tags = information[:tags]
        required = %w[_atom_site_fract_x _atom_site_fract_y _atom_site_fract_z]
        missing = required - tags
        unless missing.empty?
          raise ParseError,
                "CIF atom_site loop needs #{missing.join(', ')} (line #{information[:line]})"
        end
        if tags.intersect?(%w[_atom_site_cartn_x _atom_site_cartn_y _atom_site_cartn_z])
          raise ParseError,
                'CIF atom_site loop: Cartesian coordinates are unsupported; ' \
                'provide _atom_site_fract_x/_y/_z'
        end

        information[:rows].map do |row|
          element = atom_element(row)
          validate_occupancy(row['_atom_site_occupancy'])
          Model::Atom.new(
            element: element,
            x_fract: numeric(row['_atom_site_fract_x'], '_atom_site_fract_x'),
            y_fract: numeric(row['_atom_site_fract_y'], '_atom_site_fract_y'),
            z_fract: numeric(row['_atom_site_fract_z'], '_atom_site_fract_z'),
            atom_title: row['_atom_site_label']&.value
          )
        end
      end

      def atom_element(row)
        symbol = row['_atom_site_type_symbol']
        label = row['_atom_site_label']
        source = symbol || label
        unless source
          raise ParseError,
                'CIF atom_site loop has neither _atom_site_type_symbol ' \
                'nor _atom_site_label'
        end

        raw = source.value.to_s.strip
        element = if symbol
                    symbol_element(raw)
                  else
                    raw[/\A[A-Z][a-z]?/]
                  end
        return element if element&.match?(/\A[A-Z][a-z]?\z/)

        raise ParseError,
              "CIF cannot derive an element symbol from #{raw.inspect} (line #{source.line})"
      end

      def symbol_element(raw)
        letters = raw[/\A[A-Za-z]+/]
        return nil unless letters&.length&.between?(1, 2)

        letters[0].upcase + letters[1..].to_s.downcase
      end

      def validate_occupancy(token)
        numeric(token, '_atom_site_occupancy') if token
      end

      def numeric(token, what)
        raw = token.value.strip
        cleaned = Cif.strip_uncertainty(raw)
        unless cleaned.match?(NUMBER)
          raise ParseError,
                "CIF #{what}: invalid number #{raw.inspect} (line #{token.line})"
        end

        Float(cleaned)
      end

      def number_string(token, what)
        Cif.format_number(numeric(token, what))
      end
    end

    # Deterministic minimal CIF writer for one crystal: data block with
    # cell tags, optional space group, and an atom_site loop with
    # fractional coordinates.
    class Writer
      SIMPLE_VALUE = %r{\A[A-Za-z0-9][A-Za-z0-9_.+()/-]*\z}

      def initialize(crystal)
        @crystal = crystal
      end

      def write
        lines = ["data_#{block_name}"]
        CELL_TAGS.each do |attribute, tag|
          value = @crystal.public_send(attribute)
          lines << "#{tag} #{cell_number(value)}" if value
        end
        lines << "_symmetry_space_group_name_H-M #{quote(@crystal.spacegroup)}" if @crystal.spacegroup
        write_atoms(lines) unless @crystal.atoms.empty?
        "#{lines.join("\n")}\n"
      end

      private

      def block_name
        name = @crystal.name.to_s.strip
        return 'crystal' if name.empty?

        name.gsub(/\s+/, '_')
      end

      def write_atoms(lines)
        lines << 'loop_'
        lines.push('_atom_site_label', '_atom_site_type_symbol',
                   '_atom_site_fract_x', '_atom_site_fract_y',
                   '_atom_site_fract_z')
        @crystal.atoms.each_with_index do |atom, index|
          label = atom.atom_title.to_s.empty? ? "#{atom.element}#{index + 1}" : atom.atom_title
          lines << [quote(label), quote(atom.element),
                    fraction(atom.x_fract, atom), fraction(atom.y_fract, atom),
                    fraction(atom.z_fract, atom)].join(' ')
        end
      end

      def cell_number(value)
        Cif.format_number(Float(value))
      rescue ArgumentError, TypeError
        value.to_s
      end

      def fraction(value, atom)
        if value.nil?
          raise ParseError,
                "CIF output needs fractional coordinates on atom #{atom.element}"
        end

        Cif.format_number(value.to_f)
      end

      def quote(value)
        text = value.to_s
        return text if !text.start_with?('_') && text.match?(SIMPLE_VALUE)
        return "'#{text}'" unless text.include?("'")
        return %("#{text}") unless text.include?('"')

        raise ParseError, "CIF cannot quote value #{text.inspect}"
      end
    end
  end
end

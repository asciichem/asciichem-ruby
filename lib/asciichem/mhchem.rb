# frozen_string_literal: true

module AsciiChem
  # mhchem (LaTeX `\ce{...}` / `\pu{...}`) import into the semantic
  # model (asciichem-ruby#345). The importer translates the supported
  # mhchem subset into canonical AsciiChem text and parses that with
  # the one parser, so the model is always the AsciiChem model.
  #
  #   AsciiChem::Mhchem.parse(source)      # => Model::Formula
  #   AsciiChem::Mhchem.translate(source)  # => AsciiChem text
  module Mhchem
    ARROWS = {
      '<=>>' => '<=>',
      '<<=>' => '<=>',
      '<=>' => '<=>',
      '<->' => '<->',
      '->' => '->',
      '<-' => '<-'
    }.freeze

    BONDS = {
      '~>' => '~>',
      '>-' => '>-',
      '-<' => '-<',
      '~~' => '~~',
      '-' => '-',
      '=' => '=',
      '#' => '#'
    }.freeze

    BOND_COMMANDS = {
      '-' => '-',
      '=' => '=',
      '#' => '#',
      '->' => '~>',
      '>' => '>-',
      '<' => '-<',
      '~' => '~~',
      '~~' => '~~'
    }.freeze

    STATE_MARKERS = [
      ['\\text{(aq)}', '(aq)'],
      ['\\text{(s)}', '(s)'],
      ['\\text{(l)}', '(l)'],
      ['\\text{(g)}', '(g)'],
      ['(aq)', '(aq)'],
      ['(s)', '(s)'],
      ['(l)', '(l)'],
      ['(g)', '(g)']
    ].freeze

    CHARGE = /\A(?:\d*[+-]|[+-]\d*)\z/

    module_function

    def translate(source)
      Translator.new(source.to_s).translate
    end

    def parse(source)
      AsciiChem.parse(translate(source))
    end

    # Source-level reader for a sequence of \ce{...} and \pu{...} macros.
    class Translator
      def initialize(source)
        @source = source
        @length = source.length
        @position = 0
      end

      def translate
        chunks = []
        loop do
          skip_whitespace
          break if eof?

          chunks << read_macro
        end
        error(0, 'input is empty') if chunks.empty?
        chunks.join(' ')
      end

      private

      def read_macro
        if starts_with?('\ce{')
          start = @position
          @position += 4
          CeReader.new(read_brace_content(start), start + 4).translate
        elsif starts_with?('\pu{')
          start = @position
          @position += 4
          content = read_brace_content(start).strip
          error(start, 'empty \\pu{}') if content.empty?
          error(start, 'backtick in \\pu{} is unsupported') if content.include?('`')
          "`#{content}`"
        else
          error(@position, 'expected \\ce{...} or \\pu{...}')
        end
      end

      def eof?
        @position >= @length
      end

      def starts_with?(text)
        @source[@position, text.length] == text
      end

      def skip_whitespace
        @position += 1 while !eof? && whitespace?(@source[@position])
      end

      def whitespace?(char)
        [" ", "\t", "\n", "\r"].include?(char)
      end

      # Reads the content of a `{...}` group, balancing nested braces
      # and skipping escaped characters. Assumes @position sits
      # immediately after the opening `{`.
      def read_brace_content(start)
        depth = 1
        index = @position
        content_start = index
        while index < @length
          char = @source[index]
          case char
          when '\\'
            index += 2
            next
          when '{'
            depth += 1
          when '}'
            depth -= 1
            if depth.zero?
              @position = index + 1
              return @source[content_start...index]
            end
          end
          index += 1
        end
        raise ParseError, error_message(start, 'unterminated macro group')
      end

      def error(index, message)
        raise ParseError, error_message(index, message)
      end

      def error_message(index, message)
        "mhchem: #{message} at character #{index + 1}"
      end
    end

    # Shared scanning helpers for one translated content string.
    module Scanner
      def initialize(content, base)
        @content = content
        @base = base
        @position = 0
        @length = content.length
      end

      private

      def eof?
        @position >= @length
      end

      def current
        @content[@position]
      end

      def peek(offset = 1)
        @content[@position + offset]
      end

      def starts_with?(text)
        @content[@position, text.length] == text
      end

      def whitespace?(char)
        [" ", "\t", "\n", "\r"].include?(char)
      end

      def skip_whitespace
        @position += 1 while !eof? && whitespace?(current)
      end

      def error(index, message)
        raise ParseError,
              "mhchem: #{message} at character #{@base + index + 1}"
      end

      def read_digits
        start = @position
        @position += 1 while !eof? && current&.match?(/[0-9]/)
        return nil if @position == start

        @content[start...@position]
      end

      def state_at
        STATE_MARKERS.each do |spelling, canonical|
          return [spelling, canonical] if starts_with?(spelling)
        end
        nil
      end

      def parse_state
        save = @position
        skip_whitespace
        marker = state_at
        if marker
          spelling, canonical = marker
          @position += spelling.length
          after_state_boundary
          canonical
        else
          @position = save
          nil
        end
      end

      def after_state_boundary
        return if eof? || whitespace?(current) || ['+', '.', '·'].include?(current)
        return if starts_with?('\cdot') || arrow_at

        error(@position, "unexpected #{current.inspect} after state marker")
      end

      def arrow_at
        ARROWS.keys.find { |arrow| starts_with?(arrow) }
      end
    end

    # Translates a \ce{...} body into canonical AsciiChem text.
    class CeReader
      include Scanner

      def translate
        text = parse_chain
        skip_whitespace
        error(@position, "unexpected #{current.inspect}") unless eof?
        text
      end

      private

      def parse_chain
        text = parse_side
        loop do
          skip_whitespace
          break if eof?

          arrow = arrow_at
          error(@position, "unexpected #{current.inspect}") unless arrow

          @position += arrow.length
          conditions = parse_conditions
          text += " #{ARROWS.fetch(arrow)}#{conditions}"
          skip_whitespace
          error(@position, 'missing product after arrow') if eof?
          text += " #{parse_side}"
        end
        text
      end

      def parse_side
        terms = []
        skip_whitespace
        terms << parse_term
        loop do
          skip_whitespace
          break if eof? || arrow_at

          error(@position, "unexpected #{current.inspect}") unless current == '+'

          @position += 1
          skip_whitespace
          error(@position, "missing term after '+'") if eof? || arrow_at
          terms << parse_term
        end
        terms.join(' + ')
      end

      def parse_conditions
        return '' unless current == '['

        above, = read_bracket
        below = nil
        below, = read_bracket if current == '['
        above = above.strip
        below = below&.strip
        if !above.empty? && below && !below.empty?
          "[#{above}][#{below}]"
        elsif !above.empty?
          "[#{above}]"
        elsif below && !below.empty?
          "[][#{below}]"
        else
          ''
        end
      end

      def read_bracket
        start = @position
        @position += 1
        content_start = @position
        while !eof? && current != ']'
          error(@position, 'nested bracket in arrow conditions') if current == '['
          error(@position, 'command in arrow conditions is unsupported') if current == '\\'
          @position += 1
        end
        error(start, 'unterminated arrow conditions') if eof?
        content = @content[content_start...@position]
        @position += 1
        [content, content_start]
      end

      def parse_term
        return parse_math_term if current == '$'

        components = [parse_component]
        loop do
          save = @position
          skip_whitespace
          if adduct_separator_at?
            consume_adduct_separator
            skip_whitespace
            components << parse_component
          else
            @position = save
            break
          end
        end
        components.join(' . ')
      end

      def parse_math_term
        start = @position
        @position += 1
        content_start = @position
        @position += 1 while !eof? && current != '$'
        error(start, 'unterminated $...$ math') if eof?
        content = @content[content_start...@position]
        @position += 1
        error(start, 'empty $...$ math') if content.strip.empty?
        error(start, 'backtick in $...$ math is unsupported') if content.include?('`')
        "`#{content.strip}`"
      end

      def adduct_separator_at?
        current == '.' || current == '·' || starts_with?('\cdot')
      end

      def consume_adduct_separator
        if starts_with?('\cdot')
          @position += 5
          @position += 2 if current == '{' && peek == '}'
        else
          @position += 1
        end
      end

      def parse_component
        coefficient = read_digits
        if coefficient
          skip_whitespace
          error(@position, 'coefficient without a formula') if eof? || adduct_separator_at? || current == '+' || arrow_at
        end
        body, state, next_position = FormulaReader.new(@content, @base).read(@position)
        @position = next_position
        error(@position, 'expected a chemical formula') if body.empty?
        "#{normalize_coefficient(coefficient)}#{body}#{state}"
      end

      def normalize_coefficient(digits)
        return '' unless digits

        trimmed = digits.sub(/\A0+/, '')
        trimmed.empty? ? '0' : trimmed
      end
    end

    # Parses one formula body (atoms, groups, bonds, isotopes, charges,
    # scripts, phase markers).
    class FormulaReader
      include Scanner

      def read(position)
        @position = position
        text, state = parse_formula
        [text, state.to_s, @position]
      end

      private

      def parse_formula(terminator = nil, top_level: true)
        text = +''
        last_kind = nil
        loop do
          break if eof?
          break if terminator && current == terminator
          break if top_level && top_delimiter_at?
          break if whitespace?(current)

          if ['(', '['].include?(current)
            text << parse_group
            last_kind = :group
          elsif current == '^'
            fragment, last_kind = parse_caret(last_kind)
            text << fragment
          elsif current == '_'
            text << parse_explicit_subscript
          elsif starts_with?('\equiv') && !peek(6)&.match?(/[A-Za-z]/)
            text << parse_equiv
            last_kind = :bond
          elsif starts_with?('\bond')
            text << parse_bond_command(@position)
            last_kind = :bond
          elsif current == '\\'
            parse_command
          elsif (bond = bond_at)
            @position += bond.length
            text << BONDS.fetch(bond)
            last_kind = :bond
          elsif current&.match?(/[A-Z]/)
            text << parse_element
            last_kind = :atom
          else
            error(@position, "unsupported construct #{current.inspect}")
          end
        end
        state = top_level ? parse_state : nil
        [text, state]
      end

      def top_delimiter_at?
        return true if current == '+' && !charge_sign?

        current == '.' || current == '·' || starts_with?('\cdot') ||
          !arrow_at.nil? || !state_at.nil?
      end

      def parse_element
        symbol = /\A[A-Z][a-z]?/.match(@content[@position..])[0]
        @position += symbol.length
        symbol + parse_suffix(:atom)
      end

      def parse_group
        open = current
        close = open == '(' ? ')' : ']'
        start = @position
        @position += 1
        inner, = parse_formula(close, top_level: false)
        error(start, 'empty group') if inner.empty?
        error(start, 'unterminated group') if eof?
        @position += 1
        "#{open}#{inner}#{close}#{parse_suffix(:group)}"
      end

      def parse_suffix(kind)
        digits = read_digits
        if digits
          if charge_sign?
            error(@position, 'charge on a group is unsupported') if kind == :group
            sign = current
            @position += 1
            return "^#{digits}#{sign}"
          end
          return "_#{digits}"
        end
        return '' unless charge_sign?

        error(@position, 'charge on a group is unsupported') if kind == :group

        sign = current
        @position += 1
        "^#{sign}"
      end

      def charge_sign?
        return false unless ['+', '-'].include?(current)

        after = peek
        after.nil? || whitespace?(after) || ['(', '.', '·'].include?(after)
      end

      # Returns [emitted_text, new_last_kind].
      def parse_caret(last_kind)
        start = @position
        raw = read_script_argument
        if last_kind.nil? || last_kind == :bond
          error(start, "unsupported superscript #{raw.inspect} before an element") unless raw.match?(/\A\d+\z/)
          following = @content[@position..]
          error(start, 'isotope prefix without a following element') unless following&.match?(/\A(?:[A-Z][a-z]?|\^|_)/)
          return ["^#{raw}", last_kind]
        end
        error(start, 'charge on a group is unsupported') if last_kind == :group
        error(start, "unsupported superscript #{raw.inspect}") unless raw.match?(CHARGE)
        ["^#{raw}", :atom]
      end

      def parse_explicit_subscript
        start = @position
        raw = read_script_argument
        error(start, "unsupported subscript #{raw.inspect}") unless raw.match?(/\A\d+\z/)
        "_#{raw}"
      end

      def read_script_argument
        @position += 1
        if current == '{'
          @position += 1
          start = @position
          @position += 1 while !eof? && current != '}'
          error(start - 2, 'unterminated script group') if eof?
          raw = @content[start...@position]
          @position += 1
          raw
        else
          start = @position
          @position += 1 while !eof? && current&.match?(/[0-9+-]/)
          @content[start...@position].to_s
        end
      end

      def parse_equiv
        @position += 6
        @position += 2 if current == '{' && peek == '}'
        '#'
      end

      def bond_at
        BONDS.keys.find { |bond| starts_with?(bond) }
      end

      def parse_command
        start = @position
        match = /\A\\([A-Za-z]+)/.match(@content[@position..])
        error(start, 'stray backslash') unless match
        error(start, "unsupported command \\#{match[1]}")
      end

      def parse_bond_command(start)
        @position += 5
        error(start, '\\bond needs an argument') unless current == '{'
        @position += 1
        open = @position
        @position += 1 while !eof? && current != '}'
        error(start, 'unterminated \\bond{...}') if eof?
        argument = @content[open...@position]
        @position += 1
        mapped = BOND_COMMANDS[argument.strip]
        error(start, "unsupported \\bond{#{argument}}") unless mapped
        mapped
      end
    end
  end
end

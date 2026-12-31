# frozen_string_literal: true

module AsciiChem
  # JCAMP-DX (IUPAC spectral data exchange) ingestion into the spectrum
  # model (asciichem-ruby#347).
  #
  #   AsciiChem::Jcamp.parse(source)  # => Model::Formula (one Spectrum)
  module Jcamp
    # DATA TYPE -> spectrum[...] type token.
    TYPE_MAP = Global.freeze({
      'INFRARED SPECTRUM' => 'ir',
      'INFRARED' => 'ir',
      'IR SPECTRUM' => 'ir',
      'NMR SPECTRUM' => 'nmr',
      'MASS SPECTRUM' => 'ms',
      'MS SPECTRUM' => 'ms',
      'RAMAN SPECTRUM' => 'raman',
      'UV/VIS SPECTRUM' => 'uv-vis',
      'UV-VIS SPECTRUM' => 'uv-vis',
      'FLUORESCENCE SPECTRUM' => 'fluorescence'
    })

    # LDRs the importer reads (the data records are handled separately).
    HANDLED_RECORDS = Global.freeze(%w[
      TITLE JCAMP-DX
      XUNITS YUNITS FIRSTX LASTX NPOINTS XFACTOR YFACTOR FIRSTY
    ] + ['DATA TYPE'])

    # LDRs accepted and skipped (metadata the spectrum model has no slot
    # for).
    IGNORED_RECORDS = Global.freeze(%w[
      DATA CLASS ORIGIN OWNER DATE TIME RESOLUTION
      MOLFORM TEMPERATURE PRESSURE CONCENTRATION
      SAMPLING PROCEDURE PATH LENGTH BLOCKS
      MAXY MINY DELTAX
    ] + ['CAS REGISTRY NO'])

    DATA_RECORDS = Global.freeze(['PEAK TABLE', 'XYDATA', 'XYPOINTS'])

    NUMBER = /\A[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?\z/

    module_function

    # Integral values drop the decimal (449.0 -> "449"); other values
    # keep Ruby's shortest-round-trip spelling.
    def format_number(value)
      value == value.to_i ? value.to_i.to_s : value.to_s
    end

    class << self
      def parse(source)
        Parser.new(source).parse
      end
    end

    # Line-oriented JCAMP-DX reader: LDRs up to ##END=, then one data
    # record (##PEAK TABLE / ##XYPOINTS / ##XYDATA).
    class Parser
      def initialize(source)
        @lines = source.to_s.split("\n")
        @records = {}
        @data = nil
      end

      def parse
        index = 0
        saw_end = false
        while index < @lines.length
          line = @lines[index].tr("\r", "")
          line_number = index + 1
          index += 1
          next if line.strip.empty? || line.strip.start_with?('$$')
          unless line.start_with?('##')
            raise ParseError,
                  "unexpected JCAMP-DX line #{line.inspect} (line #{line_number})"
          end
          label, value = split_record(strip_comment(line), line_number)
          upper = label.upcase
          if upper == 'END'
            saw_end = true
            break
          end
          index = handle_record(upper, label, value, line_number, index)
        end
        raise ParseError, 'JCAMP-DX missing ##END= record (truncated file)' unless saw_end

        build
      end

      private

      def handle_record(upper, label, value, line_number, index)
        return index if upper.start_with?('$')

        return store_data(upper, label, value, line_number, index) if DATA_RECORDS.include?(upper)
        return index if IGNORED_RECORDS.include?(upper)
        unless HANDLED_RECORDS.include?(upper)
          raise ParseError,
                format("unsupported JCAMP-DX record ##%<label>s (line %<line>d)",
                       label: label, line: line_number)
        end

        @records[upper] = { value: value, line: line_number }
        index
      end

      def store_data(upper, label, value, line_number, index)
        if @data
          raise ParseError,
                format("duplicate JCAMP-DX data record ##%<label>s (line %<line>d)",
                       label: label, line: line_number)
        end

        form = data_form(value, upper, line_number)
        index, lines = collect_data_lines(index)
        @data = { label: upper, form: form, lines: lines, line: line_number }
        index
      end

      def strip_comment(line)
        cut = line.index('$$')
        cut ? line[0...cut].rstrip : line
      end

      def split_record(record, line_number)
        body = record[2..].to_s
        equals = body.index('=')
        raise ParseError, "malformed JCAMP-DX record at line #{line_number}" if equals.nil?

        label = body[0...equals].strip
        value = body[(equals + 1)..].to_s.strip
        raise ParseError, "malformed JCAMP-DX record at line #{line_number}" if label.empty?

        [label, value]
      end

      def collect_data_lines(index)
        lines = []
        while index < @lines.length
          raw = @lines[index].tr("\r", "")
          break if raw.start_with?('##')

          line_number = index + 1
          index += 1
          text = strip_comment(raw)
          lines << [text, line_number] unless text.strip.empty?
        end
        [index, lines]
      end

      def data_form(value, label, line_number)
        text = value.to_s.strip
        inner = text.match(/\A\((.*)\)\z/) ? Regexp.last_match(1) : text
        normalized = inner.upcase.gsub(/\s+/, '')
        form = case normalized
               when 'XY..XY' then :xy
               when 'X++(Y..Y)' then :xpp
               end
        if form.nil?
          raise ParseError,
                "unsupported JCAMP-DX data form #{value.inspect} (line #{line_number})"
        end
        if label != 'XYDATA' && form != :xy
          raise ParseError,
                "unsupported JCAMP-DX data form #{value.inspect} " \
                "for ##{label} (line #{line_number})"
        end

        form
      end

      def build
        type = spectrum_type
        unless @data
          raise ParseError,
                'JCAMP-DX has no data record (PEAK TABLE, XYDATA, or XYPOINTS)'
        end

        peaks = DataReader.new(@records).read(@data)
        Model::Formula.new(nodes: [
                             Model::Spectrum.new(type: type, params: params,
                                                 peaks: peaks)
                           ])
      end

      def params
        params = {}
        { 'TITLE' => 'title', 'XUNITS' => 'xunits',
          'YUNITS' => 'yunits' }.each do |record, key|
          text = @records.dig(record, :value).to_s.strip
          params[key] = text unless text.empty?
        end
        params
      end

      def spectrum_type
        record = @records['DATA TYPE']
        raise ParseError, 'JCAMP-DX missing ##DATA TYPE=' unless record

        key = record[:value].to_s.strip.upcase.gsub(/\s+/, ' ')
        mapped = TYPE_MAP[key]
        return mapped if mapped

        raise ParseError,
              "unsupported JCAMP-DX DATA TYPE #{record[:value].strip.inspect} " \
              "(line #{record[:line]})"
      end
    end

    # Reads the data record's numeric body: inline (XY..XY) pairs or
    # AFFN (X++(Y..Y)) rows scaled by XFACTOR/YFACTOR.
    class DataReader
      def initialize(records)
        @records = records
      end

      def read(data)
        data[:form] == :xpp ? parse_xpp(data) : parse_pairs(data)
      end

      private

      def parse_pairs(data)
        xfactor = factor('XFACTOR')
        yfactor = factor('YFACTOR')
        tokens = pair_tokens(data)
        if tokens.length.odd?
          raise ParseError,
                'JCAMP-DX pair data needs an even number of values ' \
                "(line #{tokens.last[1]})"
        end

        tokens.each_slice(2).map do |x_token, y_token|
          x = numeric(x_token[0], 'X value', x_token[1]) * xfactor
          y = numeric(y_token[0], 'Y value', y_token[1]) * yfactor
          peak(x, y)
        end
      end

      def pair_tokens(data)
        tokens = []
        data[:lines].each do |text, line_number|
          text.split(/[,\s]+/).reject(&:empty?).each do |token|
            tokens << [token, line_number]
          end
        end
        raise ParseError, "JCAMP-DX data record is empty (line #{data[:line]})" if tokens.empty?

        tokens
      end

      def parse_xpp(data)
        npoints = point_count
        delta = x_step(npoints)
        context = { delta: delta, xfactor: factor('XFACTOR'),
                    yfactor: factor('YFACTOR') }
        peaks = data[:lines].flat_map do |text, line_number|
          xpp_row(text, line_number, context)
        end
        if peaks.length != npoints
          raise ParseError,
                "JCAMP-DX ##NPOINTS=#{npoints} but data holds #{peaks.length} points"
        end

        peaks
      end

      def point_count
        record = @records['NPOINTS']
        raise ParseError, 'JCAMP-DX X++(Y..Y) data needs ##NPOINTS=' unless record

        value = numeric(record[:value], '##NPOINTS', record[:line])
        unless value == value.to_i && value.to_i.positive?
          raise ParseError,
                "JCAMP-DX ##NPOINTS: invalid count " \
                "#{record[:value].inspect} (line #{record[:line]})"
        end

        value.to_i
      end

      def x_step(npoints)
        firstx = ldr_number('FIRSTX')
        lastx = ldr_number('LASTX')
        raise ParseError, 'JCAMP-DX X++(Y..Y) data needs ##FIRSTX= and ##LASTX=' if npoints > 1 && (firstx.nil? || lastx.nil?)

        firstx ||= 0.0
        lastx ||= 0.0
        npoints > 1 ? (lastx - firstx) / (npoints - 1) : 0.0
      end

      def xpp_row(text, line_number, context)
        tokens = text.split(/[,\s]+/).reject(&:empty?)
        if tokens.length < 2
          raise ParseError,
                'JCAMP-DX X++(Y..Y) line needs an X value and Y values ' \
                "(line #{line_number})"
        end

        x_start = numeric(tokens[0], 'X value', line_number) * context[:xfactor]
        tokens[1..].each_with_index.map do |token, offset|
          y = numeric(token, 'Y value', line_number) * context[:yfactor]
          peak(x_start + (offset * context[:delta]), y)
        end
      end

      def peak(position, intensity)
        Model::Spectrum::Peak.new(
          position: Jcamp.format_number(position),
          intensity: Jcamp.format_number(intensity)
        )
      end

      def factor(label)
        ldr_number(label, 1.0)
      end

      def ldr_number(label, default = nil)
        record = @records[label]
        return default if record.nil?

        numeric(record[:value], format("##%<label>s", label: label), record[:line])
      end

      def numeric(text, what, line_number)
        cleaned = text.to_s.strip
        unless cleaned.match?(NUMBER)
          raise ParseError,
                "JCAMP-DX #{what}: invalid number #{text.inspect} " \
                "(line #{line_number})"
        end

        Float(cleaned)
      end
    end
  end
end

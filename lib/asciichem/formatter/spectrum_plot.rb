# frozen_string_literal: true

module AsciiChem
  module Formatter
    # Spectrum stick-plot SVG (asciichem-ruby#347): axes with ticks and
    # unit labels, one stick per peak proportional to its intensity, a
    # title/type label, and accessible <title>/<desc>. Deterministic
    # numeric formatting; a peak whose intensity is absent or
    # non-numeric draws at the default intensity 1 (full height when no
    # numeric intensities exist).
    class SpectrumPlot
      WIDTH = 480
      HEIGHT = 320
      LEFT = 56
      RIGHT = 20
      TOP = 36
      BOTTOM = 44
      RIGHT_X = WIDTH - RIGHT
      BOTTOM_Y = HEIGHT - BOTTOM
      PLOT_WIDTH = RIGHT_X - LEFT
      PLOT_HEIGHT = BOTTOM_Y - TOP
      X_TICKS = 4
      Y_TICKS = 3
      FONT = "Helvetica, Arial, sans-serif"
      DEFAULT_INTENSITY = 1.0

      def initialize(spectrum)
        @spectrum = spectrum
        @info = plot_info
      end

      def render
        lines = []
        lines << %(<?xml version="1.0" encoding="UTF-8"?>)
        lines << svg_open
        lines << %(  <title>#{escape("#{@info[:label]} stick plot")}</title>)
        lines << %(  <desc>#{escape(description)}</desc>)
        lines << %(  <rect width="100%" height="100%" fill="transparent"/>)
        lines << text_tag(LEFT, 22, @info[:label], size: 14, weight: 600)
        lines << line_tag(LEFT, TOP, LEFT, BOTTOM_Y, width: 1)
        lines << line_tag(LEFT, BOTTOM_Y, RIGHT_X, BOTTOM_Y, width: 1)
        append_x_axis(lines)
        append_y_axis(lines)
        lines << text_tag(LEFT + (PLOT_WIDTH / 2), HEIGHT - 8,
                          @info[:x_label], anchor: "middle")
        y_label_x = 14
        y_label_y = TOP + (PLOT_HEIGHT / 2)
        lines << text_tag(y_label_x, y_label_y, @info[:y_label],
                          anchor: "middle",
                          extra: %(transform="rotate(-90 #{y_label_x} #{y_label_y})"))
        append_sticks(lines)
        lines << %(</svg>)
        lines.join("\n")
      end

      private

      def svg_open
        label = escape_attr("#{@info[:label]} stick plot")
        [
          %(<svg xmlns="http://www.w3.org/2000/svg"),
          %(width="#{WIDTH}" height="#{HEIGHT}"),
          %(viewBox="0 0 #{WIDTH} #{HEIGHT}" role="img"),
          %(aria-label="#{label}">)
        ].join(" ")
      end

      def description
        "#{@info[:label]} stick plot with #{@info[:count]} peaks; " \
          "x: #{@info[:x_label]}, y: #{@info[:y_label]}"
      end

      def text_tag(x_pos, y_pos, content, size: 11, anchor: nil, weight: nil,
                   extra: nil)
        attributes = [%(x="#{x_pos}"), %(y="#{y_pos}")]
        attributes << %(text-anchor="#{anchor}") if anchor
        attributes << %(font-weight="#{weight}") if weight
        attributes << extra if extra
        attributes << %(font-family="#{FONT}")
        attributes << %(font-size="#{size}")
        attributes << %(fill="currentColor")
        %(  <text #{attributes.join(' ')}>#{escape(content)}</text>)
      end

      def line_tag(x_start, y_start, x_end, y_end, width:)
        %(  <line x1="#{x_start}" y1="#{y_start}" x2="#{x_end}" y2="#{y_end}" ) +
          %(stroke="currentColor" stroke-width="#{width}"/>)
      end

      def plot_info
        peaks = plotted_peaks
        low, high = x_range(peaks)
        max_y = [DEFAULT_INTENSITY,
                 peaks.map { |peak| peak[:y] }.max || DEFAULT_INTENSITY].max
        type_label = @spectrum.type ? "spectrum[#{@spectrum.type}]" : "spectrum"
        title = @spectrum.params["title"].to_s.strip
        label = title.empty? ? type_label : "#{type_label} — #{title}"
        {
          label: label,
          x_label: axis_label("position", "xunits"),
          y_label: axis_label("intensity", "yunits"),
          peaks: peaks,
          count: peaks.length,
          low: low,
          high: high,
          max_y: max_y
        }
      end

      def axis_label(default, key)
        units = @spectrum.params[key].to_s.strip
        units.empty? ? default : "#{default} (#{units})"
      end

      def plotted_peaks
        peaks = []
        @spectrum.peaks.each do |peak|
          x = numeric_value(peak.position)
          next if x.nil?

          peaks << { x: x, y: peak_intensity(peak) }
        end
        peaks
      end

      def x_range(peaks)
        xs = peaks.map { |peak| peak[:x] }
        return [0.0, 1.0] if xs.empty?

        low = xs.min
        high = xs.max
        if high <= low
          low -= 1.0
          high += 1.0
        end
        [low, high]
      end

      def append_x_axis(lines)
        span = @info[:high] - @info[:low]
        (0..X_TICKS).each do |index|
          value = @info[:low] + ((span * index) / X_TICKS.to_f)
          x = scale_x(value)
          lines << line_tag(x, BOTTOM_Y, x, BOTTOM_Y + 4, width: 1)
          lines << text_tag(x, BOTTOM_Y + 17, plot_number(value, 6),
                            anchor: "middle")
        end
      end

      def append_y_axis(lines)
        (0..Y_TICKS).each do |index|
          value = (@info[:max_y] * index) / Y_TICKS.to_f
          y = scale_y(value)
          lines << line_tag(LEFT - 4, y, LEFT, y, width: 1)
          label_y = round_half(y.to_f + 4, 1)
          lines << text_tag(LEFT - 8, format_plot_number(label_y),
                            plot_number(value, 6), anchor: "end")
        end
      end

      def append_sticks(lines)
        @info[:peaks].each do |peak|
          x = scale_x(peak[:x])
          y = scale_y(peak[:y])
          lines << line_tag(x, BOTTOM_Y, x, y, width: 1.5)
        end
      end

      def scale_x(value)
        span = @info[:high] - @info[:low]
        pixel = LEFT + ((value - @info[:low]) / span * PLOT_WIDTH)
        format_plot_number(round_half(pixel, 1))
      end

      def scale_y(value)
        clamped = value.negative? ? 0.0 : value
        pixel = BOTTOM_Y - ((clamped / @info[:max_y]) * PLOT_HEIGHT)
        format_plot_number(round_half(pixel, 1))
      end

      def numeric_value(raw)
        text = raw.to_s.strip
        return nil if text.empty?

        value = Float(text)
        value.finite? ? value : nil
      rescue ArgumentError
        nil
      end

      def peak_intensity(peak)
        raw = peak.intensity.to_s.strip
        return DEFAULT_INTENSITY if raw.empty?

        text = raw.end_with?("%") ? raw[0...-1].strip : raw
        value = numeric_value(text)
        value.nil? ? DEFAULT_INTENSITY : value
      end

      def round_half(value, digits)
        factor = 10**digits
        scaled = value * factor
        rounded = if scaled >= 0
                    (scaled + 0.5).floor
                  else
                    -(-scaled + 0.5).floor
                  end
        rounded / factor.to_f
      end

      def plot_number(value, digits)
        format_plot_number(round_half(value, digits))
      end

      def format_plot_number(value)
        value = 0.0 if value.zero?
        value == value.to_i ? value.to_i.to_s : value.to_s
      end

      def escape(string)
        string.to_s
              .gsub("&", "&amp;")
              .gsub("<", "&lt;")
              .gsub(">", "&gt;")
      end

      def escape_attr(string)
        escape(string).gsub('"', "&quot;")
      end
    end
  end
end

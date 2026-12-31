# frozen_string_literal: true

module AsciiChem
  # Resource limits for untrusted input (asciichem-rs#144).
  #
  # A hard ceiling on the input size and on bracket nesting depth,
  # enforced before the parser runs — an oversized or deeply nested
  # source is rejected with LimitError rather than exhausting memory
  # or stack. The ceiling sits far above every legitimate input (the
  # shared corpus maxes out around 3.5 KB and depth 10). Resolver
  # network responses carry the same response-size ceiling (see
  # Resolver::NetFetch / Resolver::Cache).
  module Limits
    # 1 MiB of source.
    MAX_INPUT_BYTES = 1_048_576
    # 1 MiB ceiling on any resolver HTTP response body (and the cache
    # entries written from one): the same ceiling as the parser input.
    MAX_RESPONSE_BYTES = 1_048_576
    # Resolver HTTP redirect hops (HTTPS only).
    MAX_REDIRECTS = 3
    # Nested `(` / `[` / `{` levels outside quoted text and backtick math.
    # 32 is ~3x the corpus maximum (10) and below every runtime's
    # recursion ceiling (Python ~52, Ruby ~64; Rust parses deeper than
    # INLINE_PARSE_DEPTH on its deep-stack worker).
    MAX_NESTING_DEPTH = 32
    QUOTE_CHARS = ['"', '`'].freeze

    module_function

    # The deepest bracket nesting in +text+ (quoted text and backtick
    # math are skipped — their contents are not chemistry structure).
    def nesting_depth(text)
      depth = 0
      deepest = 0
      quote = nil
      text.each_char do |char|
        if quote
          quote = nil if char == quote
        elsif QUOTE_CHARS.include?(char)
          quote = char
        elsif '([{'.include?(char)
          depth += 1
          deepest = depth if depth > deepest
        elsif ')]}'.include?(char)
          depth -= 1 if depth.positive?
        end
      end
      deepest
    end

    # Validates +text+ against the limits; raises LimitError. Returns
    # the source so callers can chain.
    def check!(text, nesting: true)
      source = text.to_s
      if source.bytesize > MAX_INPUT_BYTES
        raise LimitError,
              'input limit exceeded: ' \
              "#{source.bytesize} bytes exceeds the #{MAX_INPUT_BYTES}-byte limit"
      end

      return source unless nesting

      depth = nesting_depth(source)
      return source if depth <= MAX_NESTING_DEPTH

      raise LimitError,
            'input limit exceeded: ' \
            "nesting depth #{depth} exceeds the #{MAX_NESTING_DEPTH} limit"
    end
  end
end

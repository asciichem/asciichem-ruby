# frozen_string_literal: true

module AsciiChem
  # Per-Ractor state for lazily built shared data.
  #
  # Class and module instance variables are off-limits to non-main
  # Ractors (Ractor::IsolationError): a child Ractor may neither read
  # an unshareable value held there nor set one. Every lazily memoised
  # structure therefore lives in the current Ractor's local store —
  # the main Ractor keeps one cache shared by its threads, while each
  # child Ractor gets its own (the leptris-ruby pattern).
  module RactorState
    if defined?(Ractor)
      # Fetches (and memoises) +key+ in the current Ractor's store.
      def self.fetch(key)
        store = Ractor.current[:asciichem_ractor_state] ||= {}
        return store[key] if store.key?(key)

        store[key] = yield
      end

      # True when running on the main Ractor (the only one allowed to
      # mutate class-level state).
      def self.main?
        Ractor.current == Ractor.main
      end

      # Deep-freezes +value+ so it can be read from any Ractor — the
      # lookup tables and registries are read-only once defined. A
      # shallow freeze is not enough: a non-main Ractor may only
      # access a constant whose whole object graph is shareable.
      def self.share(value)
        Ractor.make_shareable(value)
      end
    else
      def self.fetch(key)
        @store ||= {}
        return @store[key] if @store.key?(key)

        @store[key] = yield
      end

      def self.main?
        true
      end

      def self.share(value)
        value.freeze
      end
    end
  end
end

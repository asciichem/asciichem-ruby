# frozen_string_literal: true

module AsciiChem
  module Linter
    # Check registry. Each check self-registers at file-load time via
    # `Registry.add(:name, Klass)`. The registry is a Hash; iteration
    # order is insertion order.
    module Registry
      @checks = []

      class << self
        def add(name, klass)
          return if @checks.any? { |n, _k| n == name }

          # Replaced, not mutated: the table is shared (deep-frozen)
          # so Ractors can read it.
          @checks = RactorState.share(@checks + [[name, klass]])
        end

        def all
          @checks.map { |(_name, klass)| klass }
        end

        def names
          @checks.map { |(name, _klass)| name }
        end

        # For testing: clear the registry.
        def reset
          @checks = RactorState.share([])
        end
      end
    end
  end
end

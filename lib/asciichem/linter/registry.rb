# frozen_string_literal: true

module AsciiChem
  module Linter
    # Check registry. Each check self-registers at file-load time via
    # `Registry.add(:name, Klass)`. The registry is a Hash; iteration
    # order is insertion order.
    # The check registry is global read-only content: published
    # through Global (copy-on-write, shareable) so every Ractor reads
    # the same table.
    module Registry
      class << self
        def add(name, klass)
          return if checks.any? { |n, _k| n == name }

          Global.publish(:linter_checks, checks + [[name, klass]])
        end

        def all
          checks.map { |(_name, klass)| klass }
        end

        def names
          checks.map { |(name, _klass)| name }
        end

        # For testing: clear the registry.
        def reset
          Global.publish(:linter_checks, [])
        end

        private

        def checks
          Global[:linter_checks] || []
        end
      end
    end
  end
end

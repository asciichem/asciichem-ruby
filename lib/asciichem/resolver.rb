# frozen_string_literal: true

require "asciichem/errors"

module AsciiChem
  # Resolution turns identifiers into substance records (TODO.v2 07
  # Layer 2; TODO.impl 38). Multi-source by design: every answering
  # source produces its own record with provenance, because the
  # citation track (TODO.v2 08) emits one bibitem per (substance,
  # source) the user chooses to cite.
  #
  # Sources are adapters that self-register (OCP, same pattern
  # as the linter checks). All shipped sources are on by default;
  # every result carries its source's required attribution (Common
  # Chemistry: CC BY-NC 4.0 — default-on per the maintainer decision
  # of 2026-11-11). Callers limit the set explicitly:
  # `Resolver.resolve(sources:)` or the metanorma plugin's
  # `asciichem-sources` attribute for NC-free documents.
  module Resolver
    autoload :Adapter, "asciichem/resolver/adapter"
    autoload :Cache, "asciichem/resolver/cache"
    autoload :PubChem, "asciichem/resolver/pubchem"
    autoload :Opsin, "asciichem/resolver/opsin"
    autoload :CommonChemistry, "asciichem/resolver/common_chemistry"
    autoload :Wikidata, "asciichem/resolver/wikidata"
    autoload :Chebi, "asciichem/resolver/chebi"
    autoload :Chembl, "asciichem/resolver/chembl"
    autoload :Substance, "asciichem/resolver/substance"

    # Raised when sources disagree on substance identity (cross-check
    # mode). The message lists the disagreement — never hidden.
    class Conflict < AsciiChem::Error; end

    # The shipped sources' precedence: PubChem first (the default
    # source), then OPSIN and the additional registries. Registration
    # order is not load-order deterministic once lazy autoloads fire,
    # so shipped resolution order is pinned here; other registered
    # sources follow in registration order.
    SOURCE_ORDER = Global.freeze(%w[pubchem opsin common_chemistry wikidata chebi chembl])

    # The adapter registry is global read-only content: published
    # through Global (copy-on-write, shareable) so every Ractor reads
    # the same registry; nothing per-call lives here.
    class << self
      def adapters
        Global[:resolver_adapters] || {}
      end

      def ordered_sources
        registered = adapters
        shipped = SOURCE_ORDER.filter_map { |name| [name, registered[name]] if registered.key?(name) }
        shipped + registered.reject { |name, _| SOURCE_ORDER.include?(name) }.to_a
      end

      def register(name, adapter)
        Global.publish(:resolver_adapters, adapters.merge(name.to_s => adapter))
      end

      def unregister(name)
        Global.publish(:resolver_adapters, adapters.reject { |key, _| key == name.to_s })
      end

      def [](name)
        adapters.fetch(name.to_s)
      rescue KeyError
        raise Error, "unknown resolver source #{name.inspect} (registered: #{adapters.keys.sort.join(', ')})"
      end

      # Resolves against every registered source (or the selected
      # subset), returning one Substance per source that answers (nil
      # entries dropped). Sources answer in SOURCE_ORDER (shipped)
      # then registration order. A source-level failure (HTTP error,
      # rejected request) skips that source — one dead or key-gated
      # endpoint must not poison the others; callers see what
      # answered. `now` pins the retrieval clock for recorded-fixture
      # runs (the adapters' seam).
      def resolve_all(value:, convention:, sources: nil, fetch: nil, cache: nil, refresh: false, now: nil)
        selected = sources ? Array(sources).map { |s| self[s] } : ordered_sources.map(&:last)
        selected.filter_map do |adapter_class|
          adapter = adapter_class.new
          next unless adapter.supports?(convention)

          begin
            adapter.resolve(value: value, convention: convention, fetch: fetch, cache: cache, refresh: refresh, now: now)
          rescue AsciiChem::Error
            nil
          end
        end
      end

      # First answering source wins, in registration order: stops at the
      # first hit so a single-source lookup does not query every other
      # registered source. A source-level failure still falls through to
      # the next source.
      def resolve(value:, convention:, sources: nil, fetch: nil, cache: nil, refresh: false, now: nil)
        selected = sources ? Array(sources).map { |s| self[s] } : ordered_sources.map(&:last)
        selected.each do |adapter_class|
          adapter = adapter_class.new
          next unless adapter.supports?(convention)

          begin
            substance = adapter.resolve(value: value, convention: convention,
                                        fetch: fetch, cache: cache, refresh: refresh, now: now)
            return substance if substance
          rescue AsciiChem::Error
            next
          end
        end
        nil
      end

      # Cross-check mode: all sources must agree on the primary key
      # (InChIKey) when more than one source provides one.
      def resolve!(**args)
        substances = resolve_all(**args)
        keys = substances.filter_map { |s| s.identifier_value("inchikey") }.uniq
        if keys.length > 1
          raise Conflict,
                "sources disagree on substance identity (InChIKeys: #{keys.join(' vs ')})"
        end
        substances.first
      end
    end

    # Every shipped source self-registers eagerly (autoload fires the
    # class bodies). CommonChemistry is CC BY-NC 4.0 and default-on
    # per the maintainer decision of 2026-11-11; callers that need
    # NC-free resolution limit sources explicitly.
    constants.each { |c| const_get(c) unless c == :Conflict }
  end
end

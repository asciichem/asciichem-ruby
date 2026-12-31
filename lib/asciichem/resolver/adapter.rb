# frozen_string_literal: true

module AsciiChem
  module Resolver
    # A source adapter. Subclasses register themselves:
    #
    #   class MySource < Adapter
    #     source_name :mysource
    #     supports "name", "inchikey"
    #     def fetch_record(...); end
    #   end
    #
    # `resolve` handles caching around `fetch_record`; the transport
    # (`fetch`) is injectable so specs run offline.
    class Adapter
      class << self
        # Declares the source name and registers the adapter (called
        # from the class body — `inherited` fires before the body
        # runs, so it cannot see the subclass configuration).
        # `register: false` for opt-in sources (NC-licensed): the
        # adapter exists but users must register it explicitly.
        # Global read-only content (class-body DSL): the values are
        # deep-frozen so worker Ractors can read them.
        def source_name(name = nil, register: true)
          return @source_name if name.nil?

          @source_name = Global.freeze(name.to_s)
          AsciiChem::Resolver.register(@source_name, self) if register
        end

        def supports(*conventions)
          @supported_conventions = Global.freeze(conventions.map(&:to_s))
        end

        def supported_conventions
          @supported_conventions || []
        end
      end

      def supports?(convention)
        self.class.supported_conventions.include?(convention.to_s)
      end

      # Cache-aware resolution. `fetch` must answer #get(url) -> body
      # String (NetFetch by default; specs inject recorded responses).
      # `now` pins the retrieval clock (an ISO-8601 UTC string) for
      # recorded-fixture runs — the shared corpus pins `retrievedAt`
      # so replayed records compare byte-stably; nil means the wall
      # clock.
      def resolve(value:, convention:, fetch: nil, cache: nil, refresh: false, now: nil)
        cache ||= Cache.default
        fetch ||= NetFetch.new
        key = cache.key_for(self.class.source_name, convention, value)

        unless refresh
          cached = cache.read(key)
          return cached if cached
        end

        substance = fetch_record(value: value, convention: convention, fetch: fetch, now: now)
          .tap { |s| s&.identifiers&.each { |i| i.provenance ||= default_provenance(now) } }
        cache.write(key, substance) if substance
        substance
      end

      # Not-found is nil, not an error — sources legitimately answer
      # "unknown substance" during multi-source resolution.
      def fetch_record(value:, convention:, fetch:, now: nil)
        raise NotImplementedError
      end

      def default_provenance(now: nil)
        Provenance.new(
          source: self.class.source_name,
          retrieved_at: now || Time.now.utc.strftime("%Y-%m-%dT%H:%M:%SZ"),
          attribution: attribution
        )
      end

      def attribution
        nil
      end
    end

    # Minimal stdlib HTTP transport. No runtime gem dependencies.
    # Posture (asciichem-rs#144): HTTPS only, at most
    # Limits::MAX_REDIRECTS redirects, 5s connect / 10s read timeouts,
    # and a Limits::MAX_RESPONSE_BYTES response ceiling (the declared
    # Content-Length is checked first, then the streamed body is
    # capped).
    class NetFetch
      MAX_RESPONSE_BYTES = AsciiChem::Limits::MAX_RESPONSE_BYTES

      def get(url, headers = {}, limit = AsciiChem::Limits::MAX_REDIRECTS)
        uri = URI(url)
        raise Error, "resolver URLs must be https: #{url}" unless uri.is_a?(URI::HTTPS)

        response, body = request(uri, headers)

        case response
        when Net::HTTPSuccess then body
        when Net::HTTPRedirection
          raise Error, "too many redirects" if limit.zero?

          location = response["location"]
          raise Error, "redirect without a location" unless location

          get(URI.join(uri, location).to_s, headers, limit - 1)
        when Net::HTTPNotFound then nil
        else
          raise Error, "HTTP #{response.code}: #{response.message}"
        end
      rescue Ractor::IsolationError
        # net/http opens its connection under Timeout on Ruby 3.3, and
        # the stdlib Timeout state is not shareable there: a worker
        # Ractor cannot open the socket (Ruby 3.4 lifted this).
        raise Error,
              'a live lookup needs the main Ractor on this Ruby ' \
              "(#{RUBY_VERSION}): net/http opens the connection under " \
              'Timeout, whose state a worker Ractor cannot read — resolve ' \
              'once on the main Ractor and let the cache serve the workers, ' \
              'or inject a fetch: transport'
      end

      # Reads a response body, raising when it exceeds the ceiling.
      # Public so the boundary is spec-able without a live socket.
      def self.read_capped(response)
        declared = response["content-length"]
        raise_too_large if declared && declared.to_i > MAX_RESPONSE_BYTES

        body = +""
        response.read_body do |chunk|
          body << chunk
          raise_too_large if body.bytesize > MAX_RESPONSE_BYTES
        end
        body
      end

      def self.raise_too_large
        raise Error, "resolver response exceeds the #{MAX_RESPONSE_BYTES}-byte limit"
      end

      private

      def request(uri, headers)
        merged = { "User-Agent" => "asciichem-resolver" }.merge(headers)
        response = nil
        body = nil
        Net::HTTP.start(uri.host, uri.port, use_ssl: true,
                        open_timeout: 5, read_timeout: 10) do |http|
          http.request(Net::HTTP::Get.new(uri.request_uri, merged)) do |res|
            response = res
            body = self.class.read_capped(res) if res.is_a?(Net::HTTPSuccess)
          end
        end
        [response, body]
      end
    end
  end
end

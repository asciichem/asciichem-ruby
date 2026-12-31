# frozen_string_literal: true

require "spec_helper"
require "asciichem/resolver"

module NetFetchSpec
  # Every request answers a 302, so the hop cap is the only outcome.
  class RedirectingNetFetch < AsciiChem::Resolver::NetFetch
    attr_reader :requests

    def initialize
      super
      @requests = 0
    end

    private

    def request(_uri, _headers)
      @requests += 1
      response = Net::HTTPFound.new("1.1", "302", "Found")
      response["location"] = "https://example.com/next"
      [response, nil]
    end
  end

  # Minimal stand-in for a Net::HTTPResponse: the two methods
  # read_capped uses (header lookup + body streaming).
  FakeResponse = Struct.new(:content_length, :chunks) do
    def [](key)
      key == "content-length" ? content_length : nil
    end

    def read_body(&block)
      chunks.each { |chunk| block.call(chunk) }
    end
  end
end

RSpec.describe AsciiChem::Resolver::NetFetch do
  describe ".read_capped" do
    let(:limit) { AsciiChem::Limits::MAX_RESPONSE_BYTES }

    it "returns a body at exactly the limit" do
      body = described_class.read_capped(NetFetchSpec::FakeResponse.new(nil, ["x" * limit]))
      expect(body.bytesize).to eq(limit)
    end

    it "raises when the streamed body exceeds the limit" do
      response = NetFetchSpec::FakeResponse.new(nil, ["x" * limit, "y"])
      expect { described_class.read_capped(response) }
        .to raise_error(AsciiChem::Error, /exceeds the #{limit}-byte limit/)
    end

    it "raises on an oversized Content-Length before reading the body" do
      response = NetFetchSpec::FakeResponse.new((limit + 1).to_s, [])
      expect { described_class.read_capped(response) }
        .to raise_error(AsciiChem::Error, /exceeds the #{limit}-byte limit/)
    end
  end

  describe "#get" do
    it "rejects non-https URLs before any request" do
      expect { described_class.new.get("http://example.com/x") }
        .to raise_error(AsciiChem::Error, /must be https/)
    end

    it "follows at most MAX_REDIRECTS redirects, then raises" do
      fetch = NetFetchSpec::RedirectingNetFetch.new
      expect { fetch.get("https://example.com/start") }
        .to raise_error(AsciiChem::Error, /too many redirects/)
      expect(fetch.requests).to eq(AsciiChem::Limits::MAX_REDIRECTS + 1)
    end
  end
end

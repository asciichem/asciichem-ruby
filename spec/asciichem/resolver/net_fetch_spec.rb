# frozen_string_literal: true

require "spec_helper"
require "asciichem/resolver"

module NetFetchSpec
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
  end
end

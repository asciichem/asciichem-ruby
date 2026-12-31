# frozen_string_literal: true

require "cgi"
require "yeptris/json"

module AsciiChem
  module Resolver
    # Wikidata source adapter (#349): entity lookup over the Wikidata
    # Query Service (SPARQL). One query per resolution, keyed by the
    # chemical properties: P231 CAS, P233 canonical SMILES, P234 InChI,
    # P235 InChIKey; names match the English label. CC0 licence.
    #
    # Citation profile: publisher Wikimedia Foundation, entity link
    # https://www.wikidata.org/wiki/{qid}, identifier "Wikidata {qid}".
    class Wikidata < Adapter
      source_name :wikidata
      supports "name", "cas", "inchi", "inchikey", "smiles", "canonical-smiles"

      BASE = "https://query.wikidata.org/sparql"
      FILTERS = {
        "name" => '?item rdfs:label "%<value>s"@en .',
        "cas" => '?item wdt:P231 "%<value>s" .',
        "inchi" => '?item wdt:P234 "%<value>s" .',
        "inchikey" => '?item wdt:P235 "%<value>s" .',
        "smiles" => '?item wdt:P233 "%<value>s" .',
        "canonical-smiles" => '?item wdt:P233 "%<value>s" .'
      }.freeze
      QUERY = 'SELECT ?item ?itemLabel ?cas ?inchi ?inchikey ?smiles WHERE { %<filter>s ' \
              'OPTIONAL { ?item wdt:P231 ?cas } OPTIONAL { ?item wdt:P234 ?inchi } ' \
              'OPTIONAL { ?item wdt:P235 ?inchikey } OPTIONAL { ?item wdt:P233 ?smiles } ' \
              'SERVICE wikibase:label { bd:serviceParam wikibase:language "en". } } LIMIT 1'
      private_constant :BASE, :FILTERS, :QUERY

      def fetch_record(value:, convention:, fetch:, now: nil)
        query = query_for(value, convention)
        body = fetch.get(url_for(query))
        return nil unless body

        binding = Yeptris::JSON.load(body).dig("results", "bindings", 0)
        return nil unless binding

        substance_from(binding, now)
      rescue Yeptris::JSON::ParseError => e
        raise Error, "wikidata returned malformed JSON: #{e.message}"
      end

      def attribution
        "Wikidata (CC0 1.0)"
      end

      private

      def query_for(value, convention)
        filter = FILTERS.fetch(convention.to_s) do
          raise Error, "wikidata does not support the #{convention} convention"
        end
        format(QUERY, filter: format(filter, value: escape_literal(value)))
      end

      def escape_literal(value)
        value.to_s.gsub(/["\\]/) { |char| "\\#{char}" }
      end

      def url_for(query)
        "#{BASE}?format=json&query=#{CGI.escape(query)}"
      end

      def value_of(binding, key)
        binding.dig(key, "value")
      end

      def substance_from(binding, now)
        provenance = default_provenance(now: now)
        qid = value_of(binding, "item")&.split("/")&.last
        identifiers = []
        add_identifier(identifiers, qid, "wikidata-qid", provenance)
        add_identifier(identifiers, value_of(binding, "cas"), "cas", provenance)
        add_identifier(identifiers, value_of(binding, "inchikey"), "inchikey", provenance)
        add_identifier(identifiers, value_of(binding, "inchi"), "inchi", provenance)
        smiles = value_of(binding, "smiles")
        add_identifier(identifiers, smiles, "canonical-smiles", provenance)
        return nil if identifiers.empty?

        Substance.new(
          preferred_name: value_of(binding, "itemLabel"),
          identifiers: identifiers,
          properties: [],
          structure: parse_structure(smiles)
        )
      end

      def add_identifier(list, value, convention, provenance)
        return unless value && !value.empty?

        list << Identifier.new(value: value, convention: convention, provenance: provenance)
      end

      def parse_structure(smiles)
        return nil unless smiles

        AsciiChem.parse_smiles(smiles).nodes.first
      rescue AsciiChem::ParseError
        nil
      end
    end
  end
end

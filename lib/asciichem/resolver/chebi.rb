# frozen_string_literal: true

require "cgi"
require "yeptris/json"

module AsciiChem
  module Resolver
    # ChEBI source adapter (#349): the ChEBI backend search API
    # (https://www.ebi.ac.uk/chebi/backend/api/public/es_search/).
    # One search per resolution; the term matches the ChEBI name,
    # accession, InChI, InChIKey, SMILES, and CAS registrations.
    # CC BY 4.0 licence.
    #
    # Citation profile: publisher EMBL-EBI, entry link
    # https://www.ebi.ac.uk/chebi/searchId.do?chebiId={accession},
    # identifier "ChEBI {accession}".
    class Chebi < Adapter
      source_name :chebi
      supports "name", "cas", "inchi", "inchikey", "smiles", "canonical-smiles"

      BASE = "https://www.ebi.ac.uk/chebi/backend/api/public/es_search/"
      private_constant :BASE

      def fetch_record(value:, convention:, fetch:, now: nil)
        raise Error, "chebi does not support the #{convention} convention" unless supports?(convention)

        body = fetch.get("#{BASE}?term=#{CGI.escape(value.to_s)}")
        return nil unless body

        source = Yeptris::JSON.load(body).dig("results", 0, "_source")
        return nil unless source

        substance_from(source, now)
      rescue Yeptris::JSON::ParseError => e
        raise Error, "chebi returned malformed JSON: #{e.message}"
      end

      def attribution
        "ChEBI (CC BY 4.0)"
      end

      private

      def substance_from(source, now)
        provenance = default_provenance(now: now)
        identifiers = []
        add_identifier(identifiers, source["chebi_accession"], "chebi", provenance)
        add_identifier(identifiers, source["inchikey"], "inchikey", provenance)
        add_identifier(identifiers, source["inchi"], "inchi", provenance)
        add_identifier(identifiers, source["smiles"], "canonical-smiles", provenance)
        return nil if identifiers.empty?

        Substance.new(
          preferred_name: source["name"] || source["ascii_name"],
          formula: source["formula"],
          molecular_weight: source["mass"]&.to_f,
          identifiers: identifiers,
          properties: [],
          structure: parse_structure(source["smiles"])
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

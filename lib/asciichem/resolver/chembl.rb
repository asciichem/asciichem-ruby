# frozen_string_literal: true

require "cgi"
require "yeptris/json"

module AsciiChem
  module Resolver
    # ChEMBL source adapter (#349): the ChEMBL molecule resource
    # (https://www.ebi.ac.uk/chembl/api/data/molecule.json). One
    # filtered request per resolution: pref_name for names,
    # standard_inchi_key / standard_inchi for InChI keys and strings,
    # canonical_smiles flexmatch for SMILES. CC BY-SA 3.0 licence.
    #
    # Citation profile: publisher EMBL-EBI, entry link
    # https://www.ebi.ac.uk/chembl/compound_report_card/{chembl_id}/,
    # identifier "ChEMBL {chembl_id}".
    class Chembl < Adapter
      source_name :chembl
      supports "name", "inchi", "inchikey", "smiles", "canonical-smiles"

      BASE = "https://www.ebi.ac.uk/chembl/api/data/molecule.json"
      PARAMS = {
        "name" => "pref_name__iexact",
        "inchi" => "molecule_structures__standard_inchi",
        "inchikey" => "molecule_structures__standard_inchi_key",
        "smiles" => "molecule_structures__canonical_smiles__flexmatch",
        "canonical-smiles" => "molecule_structures__canonical_smiles__flexmatch"
      }.freeze
      private_constant :BASE, :PARAMS

      def fetch_record(value:, convention:, fetch:, now: nil)
        body = fetch.get(url_for(value, convention))
        return nil unless body

        molecule = Yeptris::JSON.load(body).dig("molecules", 0)
        return nil unless molecule

        substance_from(molecule, now)
      rescue Yeptris::JSON::ParseError => e
        raise Error, "chembl returned malformed JSON: #{e.message}"
      end

      def attribution
        "ChEMBL (CC BY-SA 3.0)"
      end

      private

      def url_for(value, convention)
        param = PARAMS.fetch(convention.to_s) do
          raise Error, "chembl does not support the #{convention} convention"
        end
        "#{BASE}?#{param}=#{CGI.escape(value.to_s)}"
      end

      def substance_from(molecule, now)
        provenance = default_provenance(now: now)
        structures = molecule["molecule_structures"] || {}
        properties = molecule["molecule_properties"] || {}
        identifiers = []
        add_identifier(identifiers, molecule["molecule_chembl_id"], "chembl", provenance)
        add_identifier(identifiers, structures["standard_inchi_key"], "inchikey", provenance)
        add_identifier(identifiers, structures["standard_inchi"], "inchi", provenance)
        add_identifier(identifiers, structures["canonical_smiles"], "canonical-smiles", provenance)
        return nil if identifiers.empty?

        Substance.new(
          preferred_name: molecule["pref_name"],
          formula: properties["full_molformula"],
          molecular_weight: properties["full_mwt"]&.to_f,
          identifiers: identifiers,
          properties: [],
          structure: parse_structure(structures["canonical_smiles"])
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

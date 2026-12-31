# frozen_string_literal: true

require 'chemicalml'

module AsciiChem
  module Cml
    # Thin adapter between AsciiChem::Model and Chemicalml::Cml wire
    # classes. chemicalml 0.2.1+ merged the canonical Model into the
    # wire classes — Schema3::Atom, Schema3::Molecule, etc. handle both
    # serialization and semantics. This class:
    #
    # 1. Builds a Chemicalml::Cml::Document from AsciiChem::Model::Formula
    # 2. Serializes to XML (optionally enriching with aci: extensions)
    # 3. Parses CML XML back into AsciiChem::Model::Formula
    #
    # The aci: extension namespace (oxidation state, Lewis markers, ring
    # closures, groups, electron config, math, text, metadata) is handled
    # by post-processing the XML via Extensions and GroupExtensions.
    class Translator
      class << self
        def from_asciichem(formula)
          ensure_schema_registered!
          translation = AsciiChem::ModelAdapter.to_canonical_with_mapping(
            formula, skip_classes: TEXT_CHANNEL
          )
          xml = translation.document.to_xml
          xml = inject_atom_extensions(xml, translation.atom_mapping)
          xml = ConditionsExtensions.inject(xml, formula)
          xml = MetadataExtensions.inject(xml, formula)
          xml = inject_molecule_extensions(xml, formula, translation)
          inject_opaque(xml, formula)        end

        # Constructs whose representation is the aci: top-level text
        # channel — the canonical text render inside
        # `<aci:<element_name> position="N">`, re-parsed on read (the
        # existing channels' exact contract). Their native wire
        # emission is suppressed (`skip_classes:` on the adapter), so
        # each emits ONE representation and the three-way round trip
        # holds. Native wire remains readable on parse for
        # backwards-compat with older files (FromCanonical).
        TEXT_CHANNEL = [
          AsciiChem::Model::Adduct,
          AsciiChem::Model::Crystal,
          AsciiChem::Model::Spectrum,
          AsciiChem::Model::ZMatrix,
          AsciiChem::Model::Calculation,
          AsciiChem::Model::Mechanism,
          AsciiChem::Model::Polymer,
          AsciiChem::Model::Peptide,
          AsciiChem::Model::NucleicAcid
        ].freeze

        def to_asciichem(xml)
          ensure_schema_registered!
          extracted = extract_all(xml)
          wire_doc = Chemicalml::Cml::Document.from_xml(extracted[:cleaned_xml])
          formula = AsciiChem::ModelAdapter.from_canonical(
            wire_doc,
            ring_closures_by_atom: ring_closures_from(extracted)
          )
          restore_all(formula, wire_doc, extracted)
          formula
        end

        private

        # The atom ids whose aci:ringClosures carry a digit string —
        # the rebuilder's ring-bond transport signal.
        def ring_closures_from(extracted)
          extracted[:atom_extensions].each_with_object({}) do |(atom_id, entry), memo|
            digits = entry[:ring_closures]
            memo[atom_id] = digits if digits
          end
        end

        def extract_all(xml)
          opaque_list, cleaned_xml = OpaqueExtensions.extract(xml)
          {
            opaque: opaque_list,
            cleaned_xml: cleaned_xml,
            top_level: Extensions.extract_top_level(cleaned_xml),
            atom_extensions: Extensions.extract(cleaned_xml),
            group_extensions: GroupExtensions.extract(cleaned_xml),
            state_extensions: StateExtensions.extract(cleaned_xml),
            phase_extensions: PhaseExtensions.extract(cleaned_xml),
            metadata: MetadataExtensions.extract(cleaned_xml),
            conditions: ConditionsExtensions.extract(cleaned_xml)
          }
        end

        def restore_all(formula, wire_doc, extracted)
          Extensions.restore(formula, wire_doc, extracted[:atom_extensions])
          GroupExtensions.restore(formula, wire_doc, extracted[:group_extensions])
          StateExtensions.restore(formula, extracted[:state_extensions])
          PhaseExtensions.restore(formula, extracted[:phase_extensions])
          ConditionsExtensions.restore(formula, extracted[:conditions])
          MetadataExtensions.restore(formula, extracted[:metadata])
          Extensions.restore_top_level(formula, extracted[:top_level])
          OpaqueExtensions.restore(formula, extracted[:opaque])
        end

        def inject_atom_extensions(xml, atom_mapping)
          extensions = Extensions.collect(atom_mapping)
          Extensions.inject(xml, extensions)
        end

        def inject_molecule_extensions(xml, formula, translation)
          xml = inject_groups(xml, translation)
          xml = StateExtensions.inject(xml, StateExtensions.collect(formula))
          xml = PhaseExtensions.inject(xml, PhaseExtensions.collect(formula))
          inject_top_level(xml, formula)
        end

        def inject_groups(xml, translation)
          GroupExtensions.inject(xml, GroupExtensions.collect(translation.groups))
        end

        def inject_top_level(xml, formula)
          top_level = Extensions::TopLevel.collect(formula)
          Extensions::TopLevel.inject(xml, top_level)
        end

        def inject_opaque(xml, formula)
          OpaqueExtensions.inject(xml, formula)
        end

        def ensure_schema_registered!
          Chemicalml::Cml::Schema3.ensure_registered!
        end
      end
    end
  end
end

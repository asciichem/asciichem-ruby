# frozen_string_literal: true

module AsciiChem
  module Linter
    # Validates peptide residue codes and nucleic-acid bases on the
    # sequence nodes (asciichem-ruby#353). The parser rejects unknown
    # codes and mixed alphabets on input; this check holds the same
    # line for directly constructed models (wire ingestion, tests).
    class BiologicSequenceCheck < Base
      register :biologic_sequence

      def run(formula)
        diagnostics = []
        walk(formula) do |node|
          case node
          when AsciiChem::Model::Peptide
            check_peptide(node, diagnostics)
          when AsciiChem::Model::NucleicAcid
            check_nucleic_acid(node, diagnostics)
          end
        end
        diagnostics
      end

      private

      def check_peptide(peptide, diagnostics)
        peptide.residues.each do |residue|
          next if AsciiChem::Model::Peptide::RESIDUE_CODES.include?(residue.code)

          diagnostics << error(
            "peptide #{label(peptide)} has unknown residue code #{residue.code.inspect} " \
            "(allowed: #{AsciiChem::Model::Peptide::RESIDUE_CODES.join(', ')})",
            node: peptide
          )
        end
      end

      def check_nucleic_acid(node, diagnostics)
        allowed = AsciiChem::Model::NucleicAcid::BASES[node.kind]
        unless allowed
          diagnostics << error(
            "nucleic-acid #{label(node)} has unknown kind #{node.kind.inspect} " \
            "(allowed: #{AsciiChem::Model::NucleicAcid::KINDS.join(', ')})",
            node: node
          )
          return
        end
        node.bases.each do |base|
          next if allowed.include?(base.code)

          diagnostics << error(nucleic_base_message(node, base, allowed), node: node)
        end
      end

      def nucleic_base_message(node, base, allowed)
        prefix = "nucleic-acid #{label(node)}"
        if base.code == AsciiChem::Model::NucleicAcid::OTHER_BASE[node.kind]
          return "#{prefix} does not accept base #{base.code} " \
                 "(mixed alphabets: #{node.kind} accepts #{allowed.join(', ')})"
        end

        "#{prefix} has invalid base #{base.code.inspect} (allowed: #{allowed.join(', ')})"
      end

      def label(node)
        node.name || "unnamed"
      end
    end
  end
end

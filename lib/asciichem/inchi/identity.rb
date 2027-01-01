# frozen_string_literal: true

module AsciiChem
  module Inchi
    # Derived identity of a structure: the standard InChI string and
    # its InChIKey. Biologic nodes (polymer, peptide, nucleic-acid)
    # carry a sequence-level identity instead (asciichem-ruby#373): the
    # SHA-256 of the canonical text (`sequence_sha256`) and, where the
    # HELM exchange edge can express the node, the canonical HELM
    # string (`helm`). With expansion opted in, the expanded structure's
    # InChI/InChIKey are also populated.
    Identity = Struct.new(:inchi, :inchikey, :sequence_sha256, :helm, keyword_init: true)
  end
end

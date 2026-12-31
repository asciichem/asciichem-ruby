# frozen_string_literal: true

module AsciiChem
  # Local identity derivation (TODO.v2 10; TODO.impl 48).
  #
  # The InChI algorithm is never reimplemented: engines wrap the IUPAC
  # reference software (the standalone `inchi-1` binary here). The pipe
  # is Model::Molecule → molfile → engine → InChI/InChIKey.
  #
  # Engines are opt-in: set `AsciiChem::Inchi.engine` (or pass one per
  # call). Without an engine every derivation raises EngineMissingError
  # with install guidance — no silent fallback.
  module Inchi
    autoload :BinaryEngine, 'asciichem/inchi/binary_engine'
    autoload :Engine, 'asciichem/inchi/engine'
    autoload :Identity, 'asciichem/inchi/identity'
    autoload :NativeEngine, 'asciichem/inchi/native_engine'

    INSTALL_GUIDE = 'install the precompiled chemomer gem (gem install chemomer) ' \
                    'and set AsciiChem::Inchi.engine = ' \
                    'AsciiChem::Inchi::NativeEngine.new — or install the IUPAC ' \
                    'InChI software (https://www.inchi-trust.org/downloads/) and set ' \
                    'AsciiChem::Inchi.engine = AsciiChem::Inchi::BinaryEngine.new ' \
                    '(or pass bin: "path/to/inchi-1")'

    # Node kinds with no InChI form (asciichem-ruby#353): a polymer
    # (unspecified degree of polymerization, block copolymers) has no
    # InChI layer; peptides and nucleic acids derive identity from the
    # sequence digest, not a forged InChI. Rejection is by explicit
    # error, never a silent nil or a fabricated string.
    NOT_INCHI_ABLE = Global.freeze({
      "AsciiChem::Model::Polymer" => "polymer",
      "AsciiChem::Model::Peptide" => "peptide",
      "AsciiChem::Model::NucleicAcid" => "nucleic-acid"
    })

    class << self
      attr_accessor :engine

      # The documented kind name when the node has no InChI form
      # ("polymer", "peptide", "nucleic-acid"), else nil.
      def not_inchi_able_kind(node)
        NOT_INCHI_ABLE[node.class.name]
      end

      # Raises the `not InChI-able: <kind>` error for nodes that have
      # no InChI form; a no-op for InChI-able nodes.
      def reject_not_inchi_able!(node)
        kind = not_inchi_able_kind(node)
        raise AsciiChem::Error, "not InChI-able: #{kind}" if kind

        nil
      end

      # Derives the identity of one molecule. Falls back to the
      # configured engine when none is passed; raises
      # EngineMissingError when neither exists.
      def identity_for(molecule, engine: nil)
        reject_not_inchi_able!(molecule)
        selected = engine || self.engine
        raise EngineMissingError, "no InChI engine configured — #{INSTALL_GUIDE}" if selected.nil?

        selected.identity(molecule)
      end

      # The identity of a WRITTEN molfile through the engine's molfile
      # leg — the same engine selection and missing-engine contract as
      # {identity_for}.
      def identity_of_molfile_for(molfile, engine: nil)
        selected = engine || self.engine
        raise EngineMissingError, "no InChI engine configured — #{INSTALL_GUIDE}" if selected.nil?

        selected.identity_of_molfile(molfile)
      end
    end
  end
end

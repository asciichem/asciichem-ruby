# frozen_string_literal: true

module AsciiChem
  module Inchi
    # Abstract identity engine. Subclasses wrap an InChI
    # implementation (IUPAC software, RDKit, WASM build) behind one
    # contract. Registering an engine is how a user opts in to local
    # identity derivation — the core gem stays dependency-free.
    class Engine
      # The engine's two obligations: the Identity of a Model::Molecule,
      # and — the molfile leg of the pipe — the Identity of a WRITTEN
      # molfile (the reading the conformance truth gate asserts: a
      # writer's stereo hand lives or dies on what the engine reads
      # back, never on the bytes alone).
      def identity(_molecule)
        raise NotImplementedError, "#{self.class} must implement #identity"
      end

      def identity_of_molfile(_molfile)
        raise NotImplementedError, "#{self.class} must implement #identity_of_molfile"
      end

      # Standard InChI string of the molecule (TODO.v2 10 interface).
      def to_inchi(molecule, standard: true)
        identity = identity(molecule)
        return identity.inchi if standard

        raise ArgumentError, "#{self.class} derives standard InChI only"
      end

      # InChIKey of the molecule.
      def to_inchikey(molecule)
        identity(molecule).inchikey
      end
    end
  end
end

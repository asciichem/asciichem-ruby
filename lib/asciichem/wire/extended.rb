# frozen_string_literal: true

module AsciiChem
  module Wire
    # Beyond-formulas wire classes: mechanism, spectrum, crystal,
    # zmatrix, calculation. Emission covers the full v1 schemas;
    # ingestion (from_wire) covers the core chemistry set plus
    # mechanism and crystal — see WireAdapter.
    class MechanismFlow < Lutaml::Model::Serializable
      attribute :source, :string
      attribute :target, :string
      # Atom-map references (#351): the map number when the endpoint
      # is `:N` (the canonical source/target text stays `:N`).
      attribute :source_map, :string
      attribute :target_map, :string
      json do
        map "source", to: :source
        map "target", to: :target
        map "sourceAtomMap", to: :source_map
        map "targetAtomMap", to: :target_map
      end
    end

    class MechanismStep < Lutaml::Model::Serializable
      attribute :label, :string
      attribute :reaction, "AsciiChem::Wire::Reaction"
      attribute :flows, MechanismFlow, collection: true
      json do
        map "label", to: :label
        map "reaction", to: :reaction
        map "flows", to: :flows
      end
    end

    class Mechanism < Base
      wire_type "mechanism"

      attribute :steps, MechanismStep, collection: true
      attribute :spectators, "AsciiChem::Wire::Molecule", collection: true
      json do
        map "steps", to: :steps
        map "spectators", to: :spectators
      end
    end

    class Adduct < Base
      wire_type "adduct"

      attribute :components, Molecule, collection: true
      json do
        map "type", to: :type
        map "components", to: :components
      end
    end

    class Electron < Base
      wire_type "electron"

      attribute :coefficient, :string
      attribute :charge, :string
      json do
        map "type", to: :type
        map "coefficient", to: :coefficient
        map "charge", to: :charge
      end
    end

    class Cell < Base
      wire_type "cell"

      attribute :left, Molecule, collection: true
      attribute :right, Molecule, collection: true
      json do
        map "type", to: :type
        map "left", to: :left
        map "right", to: :right
      end
    end

    class SpectrumPeak < Lutaml::Model::Serializable
      attribute :position, :string
      attribute :intensity, :string
      attribute :multiplicity, :string
      attribute :assignment, :string
      json do
        map "position", to: :position
        map "intensity", to: :intensity
        map "multiplicity", to: :multiplicity
        map "assignment", to: :assignment
      end
    end

    class Spectrum < Base
      wire_type "spectrum"

      attribute :technique, :string
      attribute :params, Lutaml::Model::Type::Hash
      attribute :peaks, SpectrumPeak, collection: true
      json do
        map "technique", to: :technique
        map "params", to: :params
        map "peaks", to: :peaks
      end
    end

    class Crystal < Base
      wire_type "crystal"

      attribute :name, :string
      attribute :a, :float
      attribute :b, :float
      attribute :c, :float
      attribute :alpha, :float
      attribute :beta, :float
      attribute :gamma, :float
      attribute :spacegroup, :string
      attribute :atoms, Atom, collection: true
      json do
        map "name", to: :name
        map "a", to: :a
        map "b", to: :b
        map "c", to: :c
        map "alpha", to: :alpha
        map "beta", to: :beta
        map "gamma", to: :gamma
        map "spacegroup", to: :spacegroup
        map "atoms", to: :atoms
      end
    end

    class ZRow < Lutaml::Model::Serializable
      attribute :atom, :string
      attribute :ref1, :string
      attribute :distance, :string
      attribute :ref2, :string
      attribute :angle, :string
      attribute :ref3, :string
      attribute :dihedral, :string
      json do
        map "atom", to: :atom
        map "ref1", to: :ref1
        map "distance", to: :distance
        map "ref2", to: :ref2
        map "angle", to: :angle
        map "ref3", to: :ref3
        map "dihedral", to: :dihedral
      end
    end

    class ZMatrix < Base
      wire_type "zmatrix"

      attribute :rows, ZRow, collection: true
      json do
        map "rows", to: :rows
      end
    end

    class CalculatedProperty < Lutaml::Model::Serializable
      attribute :title, :string
      attribute :value, :string
      attribute :units, :string
      attribute :dict_ref, :string
      attribute :convention, :string
      json do
        map "title", to: :title
        map "value", to: :value
        map "units", to: :units
        map "dictRef", to: :dict_ref
        map "convention", to: :convention
      end
    end

    class Calculation < Base
      wire_type "calculation"

      attribute :method, :string
      attribute :basis, :string
      attribute :properties, CalculatedProperty, collection: true
      json do
        map "method", to: :method
        map "basis", to: :basis
        map "properties", to: :properties
      end
    end

    class PolymerBlock < Lutaml::Model::Serializable
      attribute :name, :string
      attribute :count, :string
      attribute :nodes, Base, collection: true
      json do
        map "name", to: :name
        map "count", to: :count
        map "nodes", to: :nodes
      end
    end

    class Polymer < Base
      wire_type "polymer"

      attribute :name, :string
      attribute :params, Lutaml::Model::Type::Hash
      attribute :blocks, PolymerBlock, collection: true
      json do
        map "type", to: :type
        map "name", to: :name
        map "params", to: :params
        map "blocks", to: :blocks
      end
    end

    class PeptideResidue < Lutaml::Model::Serializable
      attribute :code, :string
      attribute :modification, :string
      json do
        map "code", to: :code
        map "modification", to: :modification
      end
    end

    class Peptide < Base
      wire_type "peptide"

      attribute :name, :string
      attribute :direction, :string
      attribute :n_cap, :string
      attribute :c_cap, :string
      attribute :residues, PeptideResidue, collection: true
      json do
        map "type", to: :type
        map "name", to: :name
        map "direction", to: :direction
        map "N", to: :n_cap
        map "C", to: :c_cap
        map "residues", to: :residues
      end
    end

    class NucleicBase < Lutaml::Model::Serializable
      attribute :code, :string
      attribute :modification, :string
      json do
        map "code", to: :code
        map "modification", to: :modification
      end
    end

    class NucleicAcid < Base
      wire_type "nucleic-acid"

      attribute :name, :string
      attribute :kind, :string
      attribute :direction, :string
      attribute :n_cap, :string
      attribute :c_cap, :string
      attribute :bases, NucleicBase, collection: true
      json do
        map "type", to: :type
        map "name", to: :name
        map "kind", to: :kind
        map "direction", to: :direction
        map "N", to: :n_cap
        map "C", to: :c_cap
        map "bases", to: :bases
      end
    end
  end
end

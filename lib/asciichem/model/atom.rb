# frozen_string_literal: true

module AsciiChem
  module Model
    # A chemical atom: element symbol plus optional isotope, charge,
    # oxidation state, Lewis markers (lone pairs, radicals), and ring
    # closure digits.
    #
    # The semantic fix over AsciiMath: the prefix isotope (e.g. `^14` in
    # `^14C`) binds to THIS atom as the `isotope` field, not to a phantom
    # preceding element. The transform enforces the binding.
    #
    # Ring closures (SMILES-style): a digit suffix on an atom opens or
    # closes a ring. Two atoms with the same digit become bonded.
    # `C1-C-C-C-C-C1` is cyclohexane. The `ring_closures` field carries
    # the digit string (e.g. `"1"`); multiple digits mean multiple
    # open/close points (e.g. `"12"` opens/closes rings 1 and 2).
    class Atom < Node
      # 3D point value object. Used by Atom#cartesian and Atom#fractional
      # to bundle coordinate triples. Flat accessors (x2/y2/z2 and
      # x_fract/y_fract/z_fract) remain for backwards compatibility.
      Point3 = Struct.new(:x, :y, :z, keyword_init: true) do
        def to_a
          [x, y, z]
        end

        def magnitude
          return nil unless x && y && z

          Math.sqrt(x.to_f**2 + y.to_f**2 + z.to_f**2)
        end
      end

      attr_accessor :element, :isotope, :atomic_number, :subscript,
                    :superscript, :charge, :oxidation_state,
                    :lone_pairs, :radical_electrons,
                    :ring_closures, :aromatic, :hydrogens,
                    :x2, :y2, :z2, :atom_parity, :chirality,
                    :spin_multiplicity, :atom_title,
                    :x_fract, :y_fract, :z_fract,
                    :atom_map, :ligand_order

      # Cartesian point (2D if only x2/y2 set, 3D if z2 also set).
      # Returns nil if no cartesian coordinates are present.
      def cartesian
        return nil unless x2 || y2

        Point3.new(x: x2, y: y2, z: z2)
      end

      # Fractional point (crystallographic). Returns nil if no
      # fractional coordinates are present.
      def fractional
        return nil unless x_fract || y_fract

        Point3.new(x: x_fract, y: y_fract, z: z_fract)
      end

      def initialize(element:, isotope: nil, atomic_number: nil,
                     subscript: nil,
                     superscript: nil, charge: nil, oxidation_state: nil,
                     lone_pairs: nil, radical_electrons: nil,
                     ring_closures: nil, aromatic: nil, hydrogens: nil,
                     x2: nil, y2: nil, z2: nil, atom_parity: nil,
                     chirality: nil,
                     spin_multiplicity: nil, atom_title: nil,
                     x_fract: nil, y_fract: nil, z_fract: nil,
                     atom_map: nil, ligand_order: nil)
        @element = element
        @isotope = isotope
        @atomic_number = atomic_number
        @subscript = subscript
        @superscript = superscript
        @charge = charge
        @oxidation_state = oxidation_state
        @lone_pairs = lone_pairs
        @radical_electrons = radical_electrons
        @ring_closures = ring_closures
        @aromatic = aromatic
        @hydrogens = hydrogens
        @x2 = x2
        @y2 = y2
        @z2 = z2
        @atom_parity = atom_parity
        @chirality = chirality
        @spin_multiplicity = spin_multiplicity
        @atom_title = atom_title
        @x_fract = x_fract
        @y_fract = y_fract
        @z_fract = z_fract
        # The reaction atom-map number (SMILES bracket `:n`, grammar
        # `@map(n)`) — an atom-map id, never a structure field.
        @atom_map = atom_map
        # The atom's heavy ligands in the chirality marks' REFERENCE
        # order - the SMILES semantic order (previous atom, ring
        # digits in order, branches in order, continuation). Set by
        # the SMILES parser at marked centres only; every other path
        # leaves it nil (the identity convention: the chirality speaks
        # the model's own creation order). The stereo writers fold the
        # reordering parity against the bond order from it.
        @ligand_order = ligand_order
      end

      def value_attributes
        { element: element, isotope: isotope, atomic_number: atomic_number,
          subscript: subscript,
          superscript: superscript, charge: charge,
          oxidation_state: oxidation_state,
          lone_pairs: lone_pairs, radical_electrons: radical_electrons,
          ring_closures: ring_closures, aromatic: aromatic,
          hydrogens: hydrogens,
          x2: x2, y2: y2, z2: z2, atom_parity: atom_parity,
          chirality: chirality,
          spin_multiplicity: spin_multiplicity, atom_title: atom_title,
          x_fract: x_fract, y_fract: y_fract, z_fract: z_fract,
          atom_map: atom_map }
      end

      # Whole-number count the subscript denotes, with or without
      # braces: 1 when absent, nil for `{x}`, `{0.95}`, `{1-x}`.
      def subscript_count
        return 1 if subscript.nil?

        digits = subscript.to_s.delete_prefix('{').delete_suffix('}')
        digits.to_i if digits.match?(/\A\d+\z/)
      end

      def diagnostic_label
        "Atom(#{element})"
      end

      def to_s
        parts = []
        parts << ":#{lone_pairs}" if lone_pairs
        parts << element.to_s
        parts << "_#{subscript}" if subscript
        parts << "^#{isotope}" if isotope
        parts << "^#{superscript}" if superscript
        parts << "^#{charge}" if charge
        parts << "^(#{oxidation_state})" if oxidation_state
        parts << ".#{radical_electrons}" if radical_electrons
        parts << ring_closures.to_s if ring_closures
        parts << "aromatic" if aromatic
        parts << "H#{hydrogens}" if hydrogens
        "Atom(#{parts.join})"
      end
    end
  end
end

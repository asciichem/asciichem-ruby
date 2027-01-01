# frozen_string_literal: true

module AsciiChem
  # Opt-in structure expansion for biologic nodes (asciichem-ruby#373):
  # turns a fixed-size polymer, peptide, or nucleic-acid node into a
  # discrete Model::Molecule for InChI derivation. The canonical model
  # is never changed; expansion is only a derivation step bounded by a
  # documented atom cap.
  #
  # - Polymer: a single plain repeat-unit block with a finite positive
  #   integer `n` is expanded by repeating the authored repeat unit `n`
  #   times between the head and tail fragments (default H).
  # - Peptide: residues are expanded to a stereochemical SMILES chain
  #   (L configuration by default; D flips the alpha centre); prefix
  #   modifiers become N-acyl or stereo groups; N/C caps and terminal
  #   OH/NH2 suffix modifiers are supported.
  # - Nucleic acid: unmodified DNA/RNA bases are expanded to a
  #   stereochemical phosphodiester SMILES chain in 5'->3' order with
  #   free terminal OH groups.
  module BiologicExpansion
    # Documented cap on the number of atoms in an expanded structure.
    MAX_ATOMS = 256

    # Side-chain SMILES attached at the alpha carbon, in the
    # `N[C@@H](R)C(=O)` backbone order. L configuration (Ile/Thr carry
    # their side-chain stereocentre).
    PEPTIDE_SIDE_CHAINS = Global.freeze({
      "Ala" => "C",
      "Arg" => "CCCNC(=N)N",
      "Asn" => "CC(N)=O",
      "Asp" => "CC(=O)O",
      "Cys" => "CS",
      "Gln" => "CCC(N)=O",
      "Glu" => "CCC(=O)O",
      "His" => "Cc1c[nH]cn1",
      "Ile" => "[C@@H](C)CC",
      "Leu" => "CC(C)C",
      "Lys" => "CCCCN",
      "Met" => "CCSC",
      "Phe" => "Cc1ccccc1",
      "Ser" => "CO",
      "Sec" => "C[SeH]",
      "Thr" => "[C@H](O)C",
      "Trp" => "Cc1c[nH]c2ccccc12",
      "Tyr" => "Cc1ccc(O)cc1",
      "Val" => "C(C)C",
      "Pyl" => "CCCCNC(=O)[C@@H]1N=CC[C@H]1C"
    })

    # N-acyl protecting groups, written as a branch starting at the
    # carbonyl carbon bonded to the residue nitrogen.
    PEPTIDE_ACYL = Global.freeze({
      "Ac" => "C(=O)C",
      "Boc" => "C(=O)OC(C)(C)C",
      "Fmoc" => "C(=O)OCC1c2ccccc2-c2ccccc21"
    })

    # Nucleoside SMILES ordered from the 5'-O (leading atom) through
    # C5' and the sugar ring to the 3'-O (trailing atom). Concatenating
    # units with `P(=O)(O)` links the 3'-O of one unit to the 5'-O of
    # the next as a phosphodiester.
    NUCLEIC_UNITS = Global.freeze({
      "DNA" => Global.freeze({
        "A" => "OC[C@H]1O[C@@H](n2c3c(c(N)ncn3)nc2)C[C@@H]1O",
        "C" => "OC[C@H]1O[C@@H](n2c(=O)nc(N)cc2)C[C@@H]1O",
        "G" => "OC[C@H]1O[C@@H](n2c3nc(N)[nH]c(=O)c3nc2)C[C@@H]1O",
        "T" => "OC[C@H]1O[C@@H](n2c(=O)[nH]c(=O)c(C)c2)C[C@@H]1O"
      }),
      "RNA" => Global.freeze({
        "A" => "OC[C@H]1O[C@@H](n2cnc3c2ncnc3N)[C@H](O)[C@@H]1O",
        "C" => "OC[C@H]1O[C@@H](n2c(=O)nc(N)cc2)[C@H](O)[C@@H]1O",
        "G" => "OC[C@H]1O[C@@H](n2cnc3c(=O)[nH]c(N)nc23)[C@H](O)[C@@H]1O",
        "U" => "OC[C@H]1O[C@@H](n2c(=O)[nH]c(=O)cc2)[C@H](O)[C@@H]1O"
      })
    })

    class << self
      # Expands a Polymer, Peptide, or NucleicAcid node into one
      # discrete Molecule, or raises AsciiChem::Error naming why the
      # node cannot be expanded.
      def expand(node)
        case node
        when AsciiChem::Model::Peptide then expand_peptide(node)
        when AsciiChem::Model::NucleicAcid then expand_nucleic(node)
        when AsciiChem::Model::Polymer then expand_polymer(node)
        else
          raise AsciiChem::Error, "cannot expand #{node.class}"
        end
      end

      def atom_count(node)
        case node
        when AsciiChem::Model::Atom then 1
        when AsciiChem::Model::Molecule, AsciiChem::Model::Group, AsciiChem::Model::Formula
          node.nodes.sum { |child| atom_count(child) }
        else
          0
        end
      end

      private

      def expand_peptide(peptide)
        residues = peptide.n_to_c_residues
        raise AsciiChem::Error, "cannot expand peptide: sequence is empty" if residues.empty?

        validate_peptide_caps!(peptide)
        if residues.length > MAX_ATOMS
          raise AsciiChem::Error,
                "cannot expand peptide: #{residues.length} residues exceed the atom cap (#{MAX_ATOMS})"
        end

        smiles = peptide_smiles(residues, peptide.n_cap, peptide.c_cap)
        molecule_from_smiles(smiles, "peptide")
      end

      def validate_peptide_caps!(peptide)
        n_cap = peptide.n_cap
        unless n_cap.nil? || n_cap == "H" || PEPTIDE_ACYL.key?(n_cap)
          raise AsciiChem::Error,
                "cannot expand peptide: unsupported N-terminal cap #{n_cap.inspect}"
        end
        return if peptide.c_cap.nil? || %w[OH NH2].include?(peptide.c_cap)

        raise AsciiChem::Error,
              "cannot expand peptide: unsupported C-terminal cap #{peptide.c_cap.inspect}"
      end

      def peptide_smiles(residues, n_cap, c_cap)
        parts = []
        residues.each_with_index do |residue, index|
          first = index.zero?
          last = index == residues.length - 1
          parts << peptide_residue_smiles(residue, first, last, n_cap, c_cap)
        end
        parts.join
      end

      def peptide_residue_smiles(residue, first, last, n_cap, c_cap)
        code = residue.code
        modification = residue.modification
        raise AsciiChem::Error, "cannot expand peptide: unknown residue #{code.inspect}" unless code == "Gly" || code == "Pro" || PEPTIDE_SIDE_CHAINS.key?(code)

        prefix_acyl = peptide_prefix_acyl(modification)
        if first && PEPTIDE_ACYL.key?(n_cap)
          if prefix_acyl
            raise AsciiChem::Error,
                  "cannot expand peptide: two N-terminal acyl groups (#{n_cap} and #{modification})"
          end

          prefix_acyl = PEPTIDE_ACYL[n_cap]
        end
        terminal = peptide_terminal_atom(modification, last, c_cap)
        if code == "Pro" && prefix_acyl && !first
          raise AsciiChem::Error,
                "cannot expand peptide: N-acylation of internal proline is not supported"
        end

        body = peptide_backbone_smiles(code, modification, prefix_acyl)
        last ? "#{body}#{terminal}" : body
      end

      def peptide_prefix_acyl(modification)
        return nil unless modification

        return nil if %w[D L].include?(modification)

        return PEPTIDE_ACYL[modification] if PEPTIDE_ACYL.key?(modification)

        return nil if %w[OH NH2].include?(modification)

        raise AsciiChem::Error,
              "cannot expand peptide: unsupported modification #{modification.inspect}"
      end

      def peptide_terminal_atom(modification, last, c_cap)
        if %w[OH NH2].include?(modification)
          unless last
            raise AsciiChem::Error,
                  "cannot expand peptide: suffix modifier #{modification.inspect} " \
                  "on a non-terminal residue"
          end

          return modification == "OH" ? "O" : "N"
        end
        return nil unless last

        cap = c_cap || "OH"
        case cap
        when "OH" then "O"
        when "NH2" then "N"
        else
          raise AsciiChem::Error, "cannot expand peptide: unsupported C-terminal cap #{cap.inspect}"
        end
      end

      def peptide_backbone_smiles(code, modification, prefix_acyl)
        d_config = modification == "D"
        case code
        when "Gly"
          prefix_acyl ? "N(#{prefix_acyl})CC(=O)" : "NCC(=O)"
        when "Pro"
          stereo = d_config ? "@@" : "@"
          if prefix_acyl
            "N1(#{prefix_acyl})CCC[C#{stereo}H]1C(=O)"
          else
            "N1CCC[C#{stereo}H]1C(=O)"
          end
        else
          stereo = d_config ? "@" : "@@"
          acyl = prefix_acyl ? "(#{prefix_acyl})" : ""
          "N#{acyl}[C#{stereo}H](#{PEPTIDE_SIDE_CHAINS[code]})C(=O)"
        end
      end

      def expand_nucleic(node)
        bases = node.five_to_three_bases
        raise AsciiChem::Error, "cannot expand nucleic acid: sequence is empty" if bases.empty?

        validate_nucleic_caps!(node)
        raise AsciiChem::Error, "cannot expand nucleic acid: unknown kind #{node.kind.inspect}" unless AsciiChem::Model::NucleicAcid::KINDS.include?(node.kind)
        if bases.length * 15 > MAX_ATOMS
          raise AsciiChem::Error,
                "cannot expand nucleic acid: #{bases.length} bases exceed the atom cap (#{MAX_ATOMS})"
        end

        units = NUCLEIC_UNITS[node.kind]
        parts = bases.map do |base|
          if base.modification && !base.modification.empty?
            raise AsciiChem::Error,
                  "cannot expand nucleic acid: modified base #{base.code}(#{base.modification}) " \
                  "is not supported"
          end

          unit = units[base.code]
          unless unit
            raise AsciiChem::Error,
                  "cannot expand nucleic acid: base #{base.code.inspect} is not allowed in #{node.kind}"
          end

          unit
        end
        molecule_from_smiles(parts.join("P(=O)(O)"), "nucleic acid")
      end

      def validate_nucleic_caps!(node)
        unless node.n_cap.nil? || node.n_cap == "OH"
          raise AsciiChem::Error,
                "cannot expand nucleic acid: unsupported N-terminal cap #{node.n_cap.inspect}"
        end
        return if node.c_cap.nil? || node.c_cap == "OH"

        raise AsciiChem::Error,
              "cannot expand nucleic acid: unsupported C-terminal cap #{node.c_cap.inspect}"
      end

      def expand_polymer(node)
        params = node.params || {}
        n = params["n"]
        unless n.is_a?(String) && n.match?(/\A[1-9]\d*\z/)
          raise AsciiChem::Error,
                "cannot expand polymer: degree of polymerization n=#{n.inspect} " \
                "is not a fixed positive integer"
        end

        blocks = node.blocks || []
        unless blocks.length == 1 && blocks.first.name.nil? && blocks.first.count.nil?
          raise AsciiChem::Error,
                "cannot expand polymer: only a single plain repeat-unit block is expandable"
        end
        block = blocks.first
        raise AsciiChem::Error, "cannot expand polymer: repeat unit is empty" if block.nodes.empty?

        count = n.to_i
        if count > MAX_ATOMS
          raise AsciiChem::Error,
                "cannot expand polymer: n=#{count} exceeds the atom cap (#{MAX_ATOMS})"
        end

        body = smiles_for_biologic_nodes(block.nodes)
        head = cap_smiles(params["head"] || "H", "head")
        tail = cap_smiles(params["tail"] || "H", "tail")
        body_atoms = atom_count(AsciiChem.parse_smiles(body))
        if count * body_atoms > MAX_ATOMS
          raise AsciiChem::Error,
                "cannot expand polymer: expanded structure has at least " \
                "#{count * body_atoms} atoms, exceeding the atom cap (#{MAX_ATOMS})"
        end

        smiles = "#{head}#{body * count}#{tail}"
        molecule = molecule_from_smiles(smiles, "polymer")
        if atom_count(molecule) > MAX_ATOMS
          raise AsciiChem::Error,
                "cannot expand polymer: expanded structure exceeds the atom cap (#{MAX_ATOMS})"
        end

        molecule
      end

      def cap_smiles(text, label)
        stripped = text.to_s.strip
        return "" if stripped == "H"

        formula = AsciiChem.parse(stripped)
        unless formula.nodes.length == 1 && formula.nodes.first.is_a?(AsciiChem::Model::Molecule)
          raise AsciiChem::Error,
                "cannot expand polymer: #{label} fragment #{text.inspect} is not a single fragment"
        end

        smiles_for_biologic_nodes(formula.nodes.first.nodes)
      rescue AsciiChem::ParseError => e
        raise AsciiChem::Error,
              "cannot expand polymer: #{label} fragment #{text.inspect} is not supported (#{e.message})"
      end

      # Converts an AsciiChem formula-style node list (explicit bonds,
      # hydrogens as attached H markers, parenthesised branches) into a
      # SMILES fragment. Formula-compressed groups such as `C_6H_5`
      # (subscripted heavy atoms) do not define a unique structure and
      # are rejected.
      def smiles_for_biologic_nodes(nodes)
        out = +""
        pending = nil
        have_atom = false

        nodes.each do |node|
          case node
          when AsciiChem::Model::Atom
            fragment, pending, have_atom = smiles_atom_fragment(node, pending, have_atom)
            out << fragment
          when AsciiChem::Model::Bond
            raise AsciiChem::Error, "cannot expand polymer: two bond tokens in a row" if pending

            pending = node.kind
          when AsciiChem::Model::Group
            fragment, pending = smiles_group_fragment(node, pending)
            out << fragment
          when AsciiChem::Model::Molecule
            out << smiles_for_biologic_nodes(node.nodes)
          else
            raise AsciiChem::Error,
                  "cannot expand polymer: unsupported node #{node.class} in repeat unit"
          end
        end
        raise AsciiChem::Error, "cannot expand polymer: dangling bond token" if pending
        raise AsciiChem::Error, "cannot expand polymer: empty fragment" if out.empty?

        out
      end

      def smiles_atom_fragment(node, pending, have_atom)
        if node.element == "H"
          return ["#{bond_symbol(pending)}[H]", nil, true] if pending
          return ["", nil, have_atom] if have_atom

          raise AsciiChem::Error,
                "cannot expand polymer: hydrogen fragment has no attachment atom"
        end

        validate_smiles_atom!(node)
        fragment = +""
        if pending
          fragment << bond_symbol(pending)
          pending = nil
        elsif have_atom
          raise AsciiChem::Error,
                "cannot expand polymer: adjacent atoms without an explicit bond token"
        end
        fragment << node.element
        [fragment, pending, true]
      end

      def smiles_group_fragment(node, pending)
        raise AsciiChem::Error, "cannot expand polymer: grouped multiplicity is not supported" if node.multiplicity
        unless node.bracket == :paren
          raise AsciiChem::Error,
                "cannot expand polymer: only parenthesised branches are supported"
        end

        inner_nodes = node.nodes.flat_map do |child|
          child.is_a?(AsciiChem::Model::Molecule) ? child.nodes : [child]
        end
        inner = smiles_for_biologic_nodes(inner_nodes)
        branch_bond = pending ? bond_symbol(pending) : nil
        ["(#{branch_bond}#{inner})", nil]
      end

      def validate_smiles_atom!(atom)
        if atom.subscript
          raise AsciiChem::Error,
                "cannot expand polymer: formula-compressed atom #{atom.element}_#{atom.subscript} " \
                "does not define a unique structure"
        end
        unsupported = [atom.isotope, atom.atomic_number, atom.superscript, atom.charge,
                       atom.oxidation_state, atom.lone_pairs, atom.radical_electrons,
                       atom.ring_closures, atom.aromatic, atom.hydrogens, atom.atom_parity,
                       atom.chirality, atom.atom_map]
        return if unsupported.all? { |value| value.nil? || value == false }

        raise AsciiChem::Error,
              "cannot expand polymer: annotated atom #{atom.element} is not supported"
      end

      def bond_symbol(kind)
        case kind
        when :single, "-", "single" then "-"
        when :double, "=", "double" then "="
        when :triple, "#", "triple" then "#"
        when :aromatic, ":", "aromatic" then ":"
        else
          raise AsciiChem::Error, "cannot expand polymer: unsupported bond kind #{kind.inspect}"
        end
      end

      def molecule_from_smiles(smiles, kind)
        formula = AsciiChem.parse_smiles(smiles)
        molecules = formula.nodes.grep(AsciiChem::Model::Molecule)
        unless formula.nodes.length == 1 && molecules.length == 1
          raise AsciiChem::Error,
                "cannot expand #{kind}: expanded structure is not a single molecule"
        end

        molecule = molecules.first
        atoms = atom_count(molecule)
        if atoms > MAX_ATOMS
          raise AsciiChem::Error,
                "cannot expand #{kind}: expanded structure has #{atoms} atoms, " \
                "exceeding the atom cap (#{MAX_ATOMS})"
        end

        molecule
      end
    end
  end
end

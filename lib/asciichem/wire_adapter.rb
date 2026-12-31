# frozen_string_literal: true

require "yeptris/json"

module AsciiChem
  # Converts between the domain semantic model (AsciiChem::Model::*)
  # and the canonical wire form (AsciiChem::Wire::*). This is a
  # model-to-model translation in the spirit of ModelAdapter — every
  # (de)serialisation to/from JSON itself is performed by lutaml-model
  # on the Wire classes; this adapter only routes types and maps
  # fields.
  #
  # Emission (to_wire/to_model_json) covers every wire type.
  # Ingestion (from_wire/from_model_json) covers the lossless core
  # set plus mechanism, crystal, and the polymer/biologics nodes:
  # formula, atom, molecule, group, bond, identifier, name, reaction
  # (+conditions), reaction-cascade, electron-configuration,
  # embedded-math, text, mechanism (steps as canonical reaction text,
  # flows, spectators; cascade steps have no wire form), crystal (cell
  # params cast numbers ⇄ authored strings; the atoms' fractional
  # coordinates are model-only render data and a spec'd wire loss),
  # polymer, peptide, nucleic-acid. Spectrum, zmatrix and calculation
  # remain emission-only until their round-trip acceptance lands in
  # the corpus.
  module WireAdapter
    CORE_INGEST_TYPES = %w[
      formula atom molecule group bond identifier name reaction
      reaction-cascade electron-configuration embedded-math text
      mechanism crystal adduct electron cell
      polymer peptide nucleic-acid
    ].freeze

    class << self
      def to_model_json(formula)
        to_wire(formula).to_json
      end

      def from_model_json(json)
        from_wire(wire_tree_from_hash(Yeptris::JSON.load(json)))
      end

      # domain -> wire ------------------------------------------------

      def to_wire(node)
        case node
        when AsciiChem::Model::Formula then formula_to_wire(node)
        when AsciiChem::Model::Molecule then molecule_to_wire(node)
        when AsciiChem::Model::Group then group_to_wire(node)
        when AsciiChem::Model::Atom then atom_to_wire(node)
        when AsciiChem::Model::Bond then bond_to_wire(node)
        when AsciiChem::Model::Identifier then identifier_to_wire(node)
        when AsciiChem::Model::Name then name_to_wire(node)
        when AsciiChem::Model::Reaction then reaction_to_wire(node)
        when AsciiChem::Model::ReactionCascade then cascade_to_wire(node)
        when AsciiChem::Model::ElectronConfiguration then econfig_to_wire(node)
        when AsciiChem::Model::EmbeddedMath then math_to_wire(node)
        when AsciiChem::Model::Text then text_to_wire(node)
        when AsciiChem::Model::Mechanism then mechanism_to_wire(node)
        when AsciiChem::Model::Adduct then adduct_to_wire(node)
        when AsciiChem::Model::Electron then electron_to_wire(node)
        when AsciiChem::Model::Cell then cell_to_wire(node)
        when AsciiChem::Model::Spectrum then spectrum_to_wire(node)
        when AsciiChem::Model::Crystal then crystal_to_wire(node)
        when AsciiChem::Model::ZMatrix then zmatrix_to_wire(node)
        when AsciiChem::Model::Calculation then calculation_to_wire(node)
        when AsciiChem::Model::Polymer then polymer_to_wire(node)
        when AsciiChem::Model::PolymerBlock then polymer_block_to_wire(node)
        when AsciiChem::Model::Peptide then peptide_to_wire(node)
        when AsciiChem::Model::NucleicAcid then nucleic_acid_to_wire(node)
        else raise ArgumentError, "no wire form for #{node.class}"
        end
      end

      # wire -> domain ------------------------------------------------

      def from_wire(wire)
        type = wire.type
        unless CORE_INGEST_TYPES.include?(type)
          raise ArgumentError, "wire ingestion not implemented for #{type.inspect}"
        end

        send(:"#{type.tr('-', '_')}_from_wire", wire)
      end

      # Discriminator-routed tree construction from a parsed JSON
      # hash. Per-node deserialisation stays in lutaml-model; this
      # only routes `type` and re-injects routed children into
      # polymorphic collections (which lutaml deserialises flat).
      def wire_tree_from_hash(hash)
        type = hash.fetch('type') { raise KeyError, 'wire node missing type discriminator' }
        klass = AsciiChem::Wire::REGISTRY.fetch(type) do
          raise KeyError, "unknown wire node type #{type.inspect}"
        end

        wire = klass.from_json(Yeptris::JSON.dump(polymer_shallow_hash(type, hash)))
        case type
        when 'formula', 'molecule', 'group'
          wire.nodes = hash.fetch('nodes', []).map { |child| wire_tree_from_hash(child) }
        when 'reaction'
          wire.reactants = hash.fetch('reactants', []).map { |child| wire_tree_from_hash(child) }
          wire.products = hash.fetch('products', []).map { |child| wire_tree_from_hash(child) }
        when 'reaction-cascade'
          wire.steps = hash.fetch('steps', []).map { |child| wire_tree_from_hash(child) }
        when 'adduct'
          wire.components = hash.fetch('components', []).map { |child| wire_tree_from_hash(child) }
        when 'cell'
          wire.left = hash.fetch('left', []).map { |child| wire_tree_from_hash(child) }
          wire.right = hash.fetch('right', []).map { |child| wire_tree_from_hash(child) }
        when 'mechanism'
          wire.steps = hash.fetch('steps', []).map do |step_hash|
            step = AsciiChem::Wire::MechanismStep.from_json(Yeptris::JSON.dump(step_hash))
            step.reaction = wire_tree_from_hash(step_hash.fetch('reaction'))
            step
          end
          wire.spectators = hash.fetch('spectators', []).map { |child| wire_tree_from_hash(child) }
        when 'polymer'
          wire.blocks = hash.fetch('blocks', []).map { |block_hash| polymer_block_from_hash(block_hash) }
        end
        wire
      end

      # Polymer blocks carry polymorphic repeat-unit node lists that
      # lutaml deserialises flat; strip them from the outer JSON so the
      # block objects parse cleanly, then re-inject routed nodes below.
      def polymer_shallow_hash(type, hash)
        return hash unless type == 'polymer'

        blocks = hash.fetch('blocks', []).map { |block| block.except('nodes') }
        hash.merge('blocks' => blocks)
      end

      def polymer_block_from_hash(block_hash)
        block = AsciiChem::Wire::PolymerBlock.from_json(
          Yeptris::JSON.dump(block_hash.except('nodes'))
        )
        block.nodes = block_hash.fetch('nodes', []).map { |child| wire_tree_from_hash(child) }
        block
      end

      private

      def formula_to_wire(node)
        AsciiChem::Wire::Formula.new(type: 'formula', nodes: node.nodes.map { |n| to_wire(n) })
      end

      def atom_to_wire(atom)
        AsciiChem::Wire::Atom.new(
          type: 'atom',
          element: atom.element,
          isotope: digits_or_nil(atom.isotope),
          atomic_number: digits_or_nil(atom.atomic_number),
          charge: str_or_nil(atom.charge),
          subscript: digits_or_nil(atom.subscript),
          oxidation_state: str_or_nil(atom.oxidation_state),
          lone_pairs: int_or_nil(atom.lone_pairs),
          radical_electrons: int_or_nil(atom.radical_electrons),
          ring_closures: str_or_nil(atom.ring_closures),
          aromatic: bool_or_nil(atom.aromatic),
          hydrogens: int_or_nil(atom.hydrogens),
          chirality: str_or_nil(atom.chirality),
          atom_map: digits_or_nil(atom.atom_map)
        )
      end

      # Fuzz corpus inputs like `H_{2a}O` parse with the raw braced
      # text in the subscript field (the Text formatter round-trips it
      # verbatim by design). The canonical wire form carries only
      # schema-clean values; junk never enters the wire.
      def digits_or_nil(value)
        str_or_nil(value)&.then { |s| s.match?(/\A\d+\z/) ? s : nil }
      end

      def str_or_nil(value)
        value.is_a?(String) ? value : nil
      end

      def bool_or_nil(value)
        value.nil? ? nil : !!value
      end

      def int_or_nil(value)
        value.is_a?(Integer) ? value : nil
      end

      def molecule_to_wire(node)
        AsciiChem::Wire::Molecule.new(
          type: 'molecule',
          nodes: node.nodes.map { |n| to_wire(n) },
          coefficient: node.coefficient,
          stereo: stereo_to_wire(node.stereo),
          state: node.state&.to_s,
          phase: node.phase&.to_s,
          identifiers: node.identifiers.map { |i| identifier_to_wire(i) }
        )
      end

      # Stereo markers cross the wire as the v1 enum strings
      # ("R", "alpha", ...); the model carries symbols.
      def stereo_to_wire(stereo)
        return nil unless stereo

        AsciiChem::Model::Molecule::STEREO_TO_LETTER.fetch(stereo)
      end

      def stereo_from_wire(stereo)
        return nil unless stereo

        AsciiChem::Model::Molecule::STEREO_LETTERS.fetch(stereo.to_s)
      end

      def group_to_wire(node)
        AsciiChem::Wire::Group.new(
          type: 'group',
          nodes: node.nodes.map { |n| to_wire(n) },
          multiplicity: node.multiplicity,
          bracket: node.bracket.to_s
        )
      end

      def bond_to_wire(node)
        AsciiChem::Wire::Bond.new(type: 'bond', kind: node.kind.to_s,
                                  direction: str_or_nil(node.direction&.to_s))
      end

      def identifier_to_wire(node)
        AsciiChem::Wire::Identifier.new(
          type: 'identifier',
          value: node.value, convention: node.convention.to_s, dict_ref: node.dict_ref
        )
      end

      def name_to_wire(node)
        AsciiChem::Wire::Name.new(
          type: 'name',
          content: node.content, convention: node.convention, dict_ref: node.dict_ref
        )
      end

      def reaction_to_wire(node)
        AsciiChem::Wire::Reaction.new(
          type: 'reaction',
          reactants: node.reactants.map { |m| term_to_wire(m) },
          products: node.products.map { |m| term_to_wire(m) },
          arrow: node.arrow.to_s,
          conditions: conditions_to_wire(node.conditions)
        )
      end

      # A reaction term is a molecule or a free electron (grammar
      # v0.12.0).
      def term_to_wire(node)
        node.is_a?(AsciiChem::Model::Electron) ? electron_to_wire(node) : molecule_to_wire(node)
      end

      def electron_to_wire(node)
        AsciiChem::Wire::Electron.new(
          type: 'electron',
          coefficient: node.coefficient,
          charge: node.charge
        )
      end

      def cell_to_wire(node)
        AsciiChem::Wire::Cell.new(
          type: 'cell',
          left: node.left.species.map { |m| molecule_to_wire(m) },
          right: node.right.species.map { |m| molecule_to_wire(m) }
        )
      end

      def conditions_to_wire(conditions)
        return nil unless conditions

        AsciiChem::Wire::ReactionConditions.new(above: conditions.above, below: conditions.below)
      end

      def cascade_to_wire(node)
        AsciiChem::Wire::ReactionCascade.new(
          type: 'reaction-cascade',
          steps: node.steps.map { |r| reaction_to_wire(r) }
        )
      end

      def econfig_to_wire(node)
        AsciiChem::Wire::ElectronConfiguration.new(
          type: 'electron-configuration',
          orbitals: node.orbitals.map do |(label, count)|
            AsciiChem::Wire::OrbitalOccupancy.new(orbital: label.to_s, occupancy: count.to_s)
          end,
          term_symbol: term_symbol_to_wire(node.term_symbol)
        )
      end

      def term_symbol_to_wire(term)
        return nil unless term

        AsciiChem::Wire::TermSymbol.new(
          multiplicity: term.multiplicity.to_s, letter: term.letter.to_s, j_value: term.j_value.to_s
        )
      end

      def math_to_wire(node)
        AsciiChem::Wire::EmbeddedMath.new(type: 'embedded-math', source: node.source)
      end

      def text_to_wire(node)
        AsciiChem::Wire::Text.new(type: 'text', content: node.content)
      end

      def mechanism_to_wire(node)
        AsciiChem::Wire::Mechanism.new(
          type: 'mechanism',
          steps: node.steps.map { |step| mechanism_step_to_wire(step) },
          spectators: node.spectators.map { |sp| mechanism_spectator_to_wire(sp) }
        )
      end

      # Spectators are verbatim strings in the model (the mechanism
      # body is text); the wire wants molecules, so the same grammar
      # parses them here — a spectator that is not valid AsciiChem
      # cannot reach the wire and says so.
      def mechanism_spectator_to_wire(text)
        molecule_to_wire(AsciiChem.parse(text).nodes.first)
      rescue AsciiChem::ParseError
        raise AsciiChem::ParseError,
              "mechanism spectator is not valid AsciiChem: #{text.inspect}"
      end

      def mechanism_step_to_wire(step)
        AsciiChem::Wire::MechanismStep.new(
          label: step.label,
          reaction: mechanism_reaction_to_wire(step.reaction),
          flows: (step.flows || []).map do |flow|
            AsciiChem::Wire::MechanismFlow.new(
              source: flow.source, target: flow.target,
              source_map: flow.source_map, target_map: flow.target_map
            )
          end
        )
      end

      # The model keeps a step's reaction as TEXT (the mechanism body
      # is verbatim); the wire carries the typed node, so the same
      # grammar parses it here. A cascade step has no wire form —
      # MechanismStep.reaction is typed Reaction — and says so instead
      # of silently flattening the chain.
      def adduct_to_wire(node)
        AsciiChem::Wire::Adduct.new(
          type: 'adduct',
          components: node.components.map { |c| molecule_to_wire(c) }
        )
      end

      def adduct_from_wire(wire)
        AsciiChem::Model::Adduct.new(
          components: Array(wire.components).map { |c| molecule_from_wire(c) }
        )
      end

      def mechanism_reaction_to_wire(text)
        node = AsciiChem.parse(text).nodes.first
        case node
        when AsciiChem::Model::Reaction then reaction_to_wire(node)
        when AsciiChem::Model::ReactionCascade
          raise AsciiChem::ParseError,
                "mechanism step cascades have no wire form: #{text.inspect}"
        else
          raise AsciiChem::ParseError,
                "mechanism step is not a reaction: #{text.inspect}"
        end
      end

      def spectrum_to_wire(node)
        AsciiChem::Wire::Spectrum.new(
          type: 'spectrum',
          technique: node.type,
          params: node.params,
          peaks: node.peaks.map do |peak|
            AsciiChem::Wire::SpectrumPeak.new(
              position: peak.position, intensity: peak.intensity,
              multiplicity: peak.multiplicity, assignment: peak.assignment
            )
          end
        )
      end

      # The model keeps the authored strings; the wire carries the v1
      # schema's numbers. lutaml's `:float` cast silently coerces junk
      # to 0.0, so the cast is explicit: a non-numeric capture is a
      # malformed record, not a silent null (the reference's cast).
      def crystal_to_wire(node)
        AsciiChem::Wire::Crystal.new(
          type: 'crystal', name: node.name, spacegroup: node.spacegroup,
          atoms: node.atoms.map { |atom| atom_to_wire(atom) },
          **node.class::CELL_PARAMS.to_h { |key| [key, cell_number(node.public_send(key))] }.compact
        )
      end

      def cell_number(text)
        return nil if text.nil?

        Float(text)
      rescue ArgumentError
        raise AsciiChem::ParseError, "crystal cell param #{text.inspect} is not a number"
      end

      def zmatrix_to_wire(node)
        AsciiChem::Wire::ZMatrix.new(
          type: 'zmatrix',
          rows: node.rows.map do |row|
            AsciiChem::Wire::ZRow.new(
              atom: row.atom, ref1: row.ref1, distance: row.distance,
              ref2: row.ref2, angle: row.angle, ref3: row.ref3, dihedral: row.dihedral
            )
          end
        )
      end

      def calculation_to_wire(node)
        AsciiChem::Wire::Calculation.new(
          type: 'calculation',
          method: node.method, basis: node.basis,
          properties: node.properties.map do |prop|
            AsciiChem::Wire::CalculatedProperty.new(
              title: prop.title, value: prop.value, units: prop.units,
              dict_ref: prop.dict_ref, convention: prop.convention
            )
          end
        )
      end

      def polymer_to_wire(node)
        AsciiChem::Wire::Polymer.new(
          type: 'polymer',
          name: node.name,
          params: polymer_params_to_wire(node.params),
          blocks: Array(node.blocks).map { |block| polymer_block_to_wire(block) }
        )
      end

      # Only authored keys ride the wire; an empty params hash is
      # omitted (nil) per the schema's optional `params`.
      def polymer_params_to_wire(params)
        return nil if params.nil? || params.empty?

        params.to_h { |key, value| [key.to_s, value.to_s] }
      end

      def polymer_block_to_wire(block)
        AsciiChem::Wire::PolymerBlock.new(
          name: block.name,
          count: block.count,
          nodes: Array(block.nodes).map { |child| to_wire(child) }
        )
      end

      def peptide_to_wire(node)
        AsciiChem::Wire::Peptide.new(
          type: 'peptide',
          name: node.name,
          direction: node.direction,
          n_cap: node.n_cap,
          c_cap: node.c_cap,
          residues: Array(node.residues).map { |residue| peptide_residue_to_wire(residue) }
        )
      end

      def peptide_residue_to_wire(residue)
        AsciiChem::Wire::PeptideResidue.new(
          code: residue.code, modification: residue.modification
        )
      end

      def nucleic_acid_to_wire(node)
        AsciiChem::Wire::NucleicAcid.new(
          type: 'nucleic-acid',
          name: node.name,
          kind: node.kind,
          direction: node.direction,
          n_cap: node.n_cap,
          c_cap: node.c_cap,
          bases: Array(node.bases).map { |base| nucleic_base_to_wire(base) }
        )
      end

      def nucleic_base_to_wire(base)
        AsciiChem::Wire::NucleicBase.new(
          code: base.code, modification: base.modification
        )
      end

      # -- ingestion (core set) ----------------------------------------

      def formula_from_wire(wire)
        AsciiChem::Model::Formula.new(nodes: wire.nodes.map { |n| from_wire(n) })
      end

      def atom_from_wire(wire)
        AsciiChem::Model::Atom.new(
          element: wire.element, isotope: wire.isotope,
          atomic_number: wire.atomic_number, subscript: wire.subscript,
          charge: wire.charge, oxidation_state: wire.oxidation_state,
          lone_pairs: wire.lone_pairs, radical_electrons: wire.radical_electrons,
          ring_closures: wire.ring_closures,
          aromatic: wire.aromatic, hydrogens: wire.hydrogens,
          chirality: wire.chirality, atom_map: wire.atom_map
        )
      end

      def molecule_from_wire(wire)
        AsciiChem::Model::Molecule.new(
          nodes: Array(wire.nodes).map { |n| from_wire(n) },
          coefficient: wire.coefficient,
          stereo: stereo_from_wire(wire.stereo),
          state: wire.state&.to_sym,
          phase: wire.phase&.to_sym,
          identifiers: Array(wire.identifiers).map { |i| identifier_from_wire(i) }
        )
      end

      def group_from_wire(wire)
        AsciiChem::Model::Group.new(
          nodes: wire.nodes.map { |n| from_wire(n) },
          multiplicity: wire.multiplicity,
          bracket: wire.bracket&.to_sym
        )
      end

      def bond_from_wire(wire)
        AsciiChem::Model::Bond.new(kind: wire.kind.to_sym,
                                   direction: wire.direction&.to_sym)
      end

      def identifier_from_wire(wire)
        AsciiChem::Model::Identifier.new(
          value: wire.value, convention: wire.convention, dict_ref: wire.dict_ref
        )
      end

      def name_from_wire(wire)
        AsciiChem::Model::Name.new(
          content: wire.content, convention: wire.convention, dict_ref: wire.dict_ref
        )
      end

      def reaction_from_wire(wire)
        conditions = wire.conditions &&
                     AsciiChem::Model::Reaction::Conditions.new(above: wire.conditions.above,
                                                                below: wire.conditions.below)
        AsciiChem::Model::Reaction.new(
          reactants: Array(wire.reactants).map { |m| term_from_wire(m) },
          products: Array(wire.products).map { |m| term_from_wire(m) },
          arrow: wire.arrow.to_sym,
          conditions: conditions
        )
      end

      def term_from_wire(wire)
        wire.type == 'electron' ? electron_from_wire(wire) : molecule_from_wire(wire)
      end

      def electron_from_wire(wire)
        AsciiChem::Model::Electron.new(
          coefficient: wire.coefficient,
          charge: wire.charge
        )
      end

      def cell_from_wire(wire)
        AsciiChem::Model::Cell.new(
          left: AsciiChem::Model::HalfCell.new(
            species: Array(wire.left).map { |m| molecule_from_wire(m) }
          ),
          right: AsciiChem::Model::HalfCell.new(
            species: Array(wire.right).map { |m| molecule_from_wire(m) }
          )
        )
      end

      def reaction_cascade_from_wire(wire)
        AsciiChem::Model::ReactionCascade.new(
          steps: Array(wire.steps).map { |r| reaction_from_wire(r) }
        )
      end

      def mechanism_from_wire(wire)
        AsciiChem::Model::Mechanism.new(
          steps: Array(wire.steps).map { |s| mechanism_step_from_wire(s) },
          spectators: Array(wire.spectators).map { |sp| molecule_from_wire(sp).to_text }
        )
      end

      # The model keeps a step's reaction as TEXT; the wire carries the
      # typed node, so ingestion renders it back through the canonical
      # text form.
      def mechanism_step_from_wire(step)
        AsciiChem::Model::Mechanism::Step.new(
          label: step.label,
          reaction: from_wire(step.reaction).to_text,
          flows: Array(step.flows).map do |flow|
            AsciiChem::Model::Mechanism::Flow.new(
              source: flow.source, target: flow.target,
              source_map: flow.source_map, target_map: flow.target_map
            )
          end
        )
      end

      def crystal_from_wire(wire)
        params = AsciiChem::Model::Crystal::CELL_PARAMS.to_h do |key|
          [key, number_text(wire.public_send(key))]
        end.compact
        AsciiChem::Model::Crystal.new(
          name: wire.name, spacegroup: wire.spacegroup,
          atoms: Array(wire.atoms).map { |atom| atom_from_wire(atom) },
          **params
        )
      end

      # The wire's numbers cast back to the model's authored-string
      # form through the reference's f64 Display spelling: integral
      # values drop the decimal (90 renders "90", 5.64 "5.64"), and
      # scientific notation never appears (Ruby's Float#to_s switches
      # to exponents; the reference spells them out).
      def number_text(value)
        return nil if value.nil?

        float = Float(value)
        return float.to_i.to_s if (float % 1).zero?

        text = float.to_s
        return text unless text.match?(/e/i)

        format('%.20f', float).sub(/0+\z/, '').sub(/\.\z/, '')
      end

      def electron_configuration_from_wire(wire)
        AsciiChem::Model::ElectronConfiguration.new(
          orbitals: Array(wire.orbitals).map { |o| [o.orbital, o.occupancy] },
          term_symbol: wire.term_symbol &&
                       AsciiChem::Model::ElectronConfiguration::TermSymbol.new(
                         multiplicity: wire.term_symbol.multiplicity,
                         letter: wire.term_symbol.letter,
                         j_value: wire.term_symbol.j_value
                       )
        )
      end

      def embedded_math_from_wire(wire)
        AsciiChem::Model::EmbeddedMath.new(
          formula: AsciiChem::Model::EmbeddedMath.parse_math(wire.source),
          source: wire.source
        )
      end

      def text_from_wire(wire)
        AsciiChem::Model::Text.new(content: wire.content)
      end

      def polymer_from_wire(wire)
        AsciiChem::Model::Polymer.new(
          name: wire.name,
          params: polymer_params_from_wire(wire.params),
          blocks: Array(wire.blocks).map { |block| polymer_block_from_wire(block) }
        )
      end

      def polymer_params_from_wire(params)
        return {} if params.nil?

        params.to_h { |key, value| [key.to_s, value.to_s] }
      end

      def polymer_block_from_wire(block)
        AsciiChem::Model::PolymerBlock.new(
          name: block.name,
          count: block.count,
          nodes: Array(block.nodes).map { |child| from_wire(child) }
        )
      end

      def peptide_from_wire(wire)
        residues = Array(wire.residues).map do |residue|
          AsciiChem::Model::PeptideResidue.new(
            code: residue.code, modification: residue.modification
          )
        end
        AsciiChem::Model::Peptide.new(
          name: wire.name,
          direction: wire.direction || AsciiChem::Model::Peptide::DEFAULT_DIRECTION,
          n_cap: wire.n_cap,
          c_cap: wire.c_cap,
          residues: residues
        )
      end

      def nucleic_acid_from_wire(wire)
        bases = Array(wire.bases).map do |base|
          AsciiChem::Model::NucleicBase.new(
            code: base.code, modification: base.modification
          )
        end
        AsciiChem::Model::NucleicAcid.new(
          name: wire.name,
          kind: wire.kind || "DNA",
          direction: wire.direction || AsciiChem::Model::NucleicAcid::DEFAULT_DIRECTION,
          n_cap: wire.n_cap,
          c_cap: wire.c_cap,
          bases: bases
        )
      end
    end
  end
end

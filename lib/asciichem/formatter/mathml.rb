# frozen_string_literal: true

require "moxml"
require "mml"

module AsciiChem
  module Formatter
    # Renders a Model tree as presentation MathML.
    #
    # The headline semantic fix lives here: prefix isotopes bind to the
    # atom, so `^14C` renders as `<msup><mi>C</mi><mn>14</mn></msup>`
    # (Carbon with 14 as superscript). AsciiMath would emit
    # `<msup><mi></mi><mn>14</mn></msup><mi>C</mi>` — a phantom base
    # followed by a sibling atom, which loses the binding.
    class Mathml < Base
      MATHML_NS = "http://www.w3.org/1998/Math/MathML".freeze
      # Marks the embedded-math host until the tree is assembled (see
      # declare_grafted_namespaces); removed before serialization.
      GRAFT_MARK = "data-aci-graft".freeze

      def initialize
        @doc = Moxml.new.create_document
      end

      # Model entry point. Returns a `<math>` element as a string.
      def visit_formula(formula)
        math = @doc.create_element("math")
        math.add_namespace(nil, MATHML_NS)
        mrow = el("mrow")
        formula.nodes.each { |n| mrow.add_child(render_node(n)) }
        math.add_child(mrow)
        @doc.add_child(@doc.create_declaration("1.0", "UTF-8", nil))
        @doc.root = math
        declare_grafted_namespaces
        # Native UTF-8 output preserves unicode arrow entities so specs
        # and downstream consumers see ⇌ and → instead of &#x21CC;.
        # Empty MathML elements are compacted back to <none/> form: the
        # L2 corpus goldens are byte-exact across the TypeScript and
        # Python implementations, whose serializers self-close.
        @doc.to_xml(encoding: "UTF-8", indent: 2, indent_text: " ")
            .gsub("<none></none>", "<none/>")
            .gsub("<mprescripts></mprescripts>", "<mprescripts/>")
      end

      def visit_molecule(molecule)
        mrow = el("mrow")
        if molecule.stereo
          mrow.add_child(mtext("(#{molecule.stereo_letter})-"))
        end
        mrow.add_child(mn(molecule.coefficient)) if molecule.coefficient
        molecule.nodes.each { |n| mrow.add_child(render_node(n)) }
        # mhchem typesets the phase as upright text.
        mrow.add_child(mtext(Model::Molecule::PHASE_SPELLINGS.fetch(molecule.phase))) if molecule.phase
        mrow.add_child(state_mark(molecule)) if molecule.state
        mrow
      end

      # The mhchem phase arrow after the formula: precipitate ↓ (the
      # solid falling out), gas ↑.
      def state_mark(molecule)
        mo(molecule.state == :precipitate ? "↓" : "↑")
      end

      def visit_atom(atom)
        base = mi(atom.element)
        # Isotope is a LEFT superscript per IUPAC (¹⁴C). Use
        # <mmultiscripts> with <mprescripts/> so the binding stays on
        # the atom — the AsciiMath `<msup><mi></mi>...<mi>C</mi>`
        # pattern (empty base + sibling) loses the binding.
        base = attach_isotope_prefix(base, atom) if atom.isotope
        base = wrap_lewis_prefix(base, atom)
        # When the atom has BOTH subscript and a superscript-style
        # marker (charge, oxidation state, or raw superscript), emit
        # a single <msubsup> rather than nesting <msub> inside <msup>.
        base = wrap_sub_and_super(base, atom)
        base = wrap_lewis_suffix(base, atom)
        base = wrap_ring_closures(base, atom)
        base
      end

      def wrap_ring_closures(base, atom)
        return base unless atom.ring_closures

        mrow = el("mrow")
        mrow.add_child(base)
        mrow.add_child(mn(atom.ring_closures))
        mrow
      end

      def attach_isotope_prefix(base, atom)
        multi = el("mmultiscripts")
        multi.add_child(base)
        multi.add_child(el("none"))
        multi.add_child(el("none"))
        multi.add_child(@doc.create_element("mprescripts"))
        # The prescript pair is (left-subscript, left-superscript):
        # the atomic number sits under the mass number — mhchem's
        # ^{227}_{90}Th reading.
        multi.add_child(atom.atomic_number ? mn(atom.atomic_number) : el("none"))
        multi.add_child(mn(atom.isotope))
        multi
      end

      def wrap_lewis_prefix(base, atom)
        return base unless atom.lone_pairs

        mrow = el("mrow")
        mrow.add_child(mtext(":" * atom.lone_pairs))
        mrow.add_child(base)
        mrow
      end

      def wrap_lewis_suffix(base, atom)
        return base unless atom.radical_electrons

        mrow = el("mrow")
        mrow.add_child(base)
        mrow.add_child(mtext("." * atom.radical_electrons))
        mrow
      end

      # Combine subscript + superscript-style marker into the right
      # MathML element. Cases:
      #   sub + super  -> <msubsup>
      #   sub only     -> <msub>
      #   super only   -> <msup> (with charge/oxidation/raw super)
      #   neither      -> base unchanged
      def wrap_sub_and_super(base, atom)
        has_sub = atom.subscript && !atom.subscript.empty?
        super_node = super_element(atom)
        return base unless has_sub || super_node
        return wrap_in_sub(base, mn(atom.subscript)) if has_sub && !super_node
        return wrap_in_sup(base, super_node) if !has_sub && super_node

        msubsup = el("msubsup")
        msubsup.add_child(base)
        msubsup.add_child(mn(atom.subscript))
        msubsup.add_child(super_node)
        msubsup
      end

      # Build the MathML element for whichever superscript-style
      # marker is set (charge > oxidation_state > raw superscript).
      # Returns nil if none is set.
      def super_element(atom)
        if atom.charge
          row = charge_row(atom.charge)
          return row if row
        end
        if atom.oxidation_state
          mrow = el("mrow")
          mrow.add_child(mi(atom.oxidation_state))
          return mrow
        end
        if atom.superscript
          return mn(atom.superscript)
        end
        nil
      end

      def charge_row(charge)
        match = charge.match(/\A(?<n>\d*)(?<sign>[+-])\z/) ||
                charge.match(/\A(?<sign>[+-])(?<n>\d*)\z/)
        return nil unless match

        mrow = el("mrow")
        mrow.add_child(mn(match[:n])) unless match[:n].empty?
        mrow.add_child(mo(match[:sign]))
        mrow
      end

      def visit_group(group)
        mrow = el("mrow")
        mrow.add_child(mo(group.open_char))
        group.nodes.each { |n| mrow.add_child(render_node(n)) }
        mrow.add_child(mo(group.close_char))
        return mrow unless group.multiplicity

        msub = el("msub")
        msub.add_child(mrow)
        msub.add_child(mn(group.multiplicity))
        msub
      end

      def visit_bond(bond)
        mo(bond.entity)
      end

      def visit_reaction(reaction)
        mrow = el("mrow")
        add_terms(mrow, reaction.reactants)
        mrow.add_child(render_arrow(reaction))
        add_terms(mrow, reaction.products)
        mrow
      end

      def visit_reaction_cascade(cascade)
        mrow = el("mrow")
        return mrow if cascade.steps.empty?

        head = cascade.steps.first
        add_terms(mrow, head.reactants)
        cascade.steps.each do |step|
          mrow.add_child(render_arrow(step))
          add_terms(mrow, step.products)
        end
        mrow
      end

      def visit_electron_configuration(ec)
        mrow = el("mrow")
        ec.orbitals.each_with_index do |(orbital, occupancy), index|
          mrow.add_child(mo(" ")) if index.positive?
          msup = el("msup")
          msup.add_child(mi(orbital))
          msup.add_child(mn(occupancy))
          mrow.add_child(msup)
        end
        mrow
      end

      def visit_embedded_math(em)
        # Embedded math crosses through the mml gem in both directions:
        # Plurimath's MathML string is parsed into a typed Mml::V3
        # graph (the MathML contract model), and each top-level child
        # is re-serialized by the framework before grafting — never
        # ad-hoc xpath surgery on the string.
        math = Mml.parse(em.formula.to_mathml, version: 3)
        mrow = el("mrow", GRAFT_MARK => "1")
        math.element_order.each do |entry|
          next unless entry.is_a?(Lutaml::Xml::Element)

          attr_name = xml_element_attribute(math.class, entry.name)
          next unless attr_name

          Array(math.public_send(attr_name)).each do |child|
            fragment = Moxml.new.parse_fragment(child.to_xml)
            # parse_fragment returns the fragment's top-level nodes
            fragment.each { |node| mrow.add_child(node) }
          end
        end
        mrow
      rescue Mml::Error, Lutaml::Model::Error, Moxml::ParseError
        el("mrow")
      end

      # The corpus golden declares the MathML namespace on every
      # grafted top-level node. Attaching a moved subtree reconciles
      # its "redundant" default declarations away (moxml >= 0.6.65), and
      # the embedded-math mrow is attached into the tree only after
      # its graft — so the declaration is restated once the tree is
      # assembled, on the hosts the graft marked.
      def declare_grafted_namespaces
        @doc.xpath("//*[@#{GRAFT_MARK}]").each do |host|
          host.children.each { |node| node.add_namespace(nil, MATHML_NS) if node.element? }
          host.remove_attribute(GRAFT_MARK)
        end
      end

      def visit_text(text)
        mtext(text.content)
      end

      # -- Beyond-formulas constructs --------------------------------
      #
      # Each renders as `<mrow><mi>kind</mi>...<mtable>...</mtable></mrow>`.
      # The leading mi identifies the construct; the mtable lays out
      # structured data. Atoms and reactions inside (e.g. crystal atoms,
      # mechanism steps) reuse the existing visit_atom / visit_reaction
      # methods — model-driven polymorphism.

      def visit_crystal(crystal)
        mrow = el("mrow")
        mrow.add_child(mi("crystal"))
        mrow.add_child(named_bracket(crystal.name)) if crystal.name
        unless cell_parameters(crystal).empty?
          mrow.add_child(simple_table(cell_parameters(crystal)))
        end
        unless crystal.atoms.empty?
          atom_rows = crystal.atoms.each_with_index.map do |atom, i|
            [mn(i + 1), render_node(atom)]
          end
          mrow.add_child(simple_table(atom_rows))
        end
        mrow
      end

      def visit_spectrum(spectrum)
        mrow = el("mrow")
        mrow.add_child(mi("spectrum"))
        mrow.add_child(named_bracket(spectrum.type)) if spectrum.type
        unless spectrum.params.empty?
          rows = spectrum.params.map do |key, value|
            [mi(key.to_s), mtext(value.to_s)]
          end
          mrow.add_child(simple_table(rows))
        end
        unless spectrum.peaks.empty?
          peak_rows = spectrum.peaks.map do |peak|
            row = [mn(peak.position), mn(peak.intensity)]
            row << mi(peak.multiplicity) if peak.multiplicity
            row << mtext(peak.assignment) if peak.assignment
            row
          end
          mrow.add_child(simple_table(peak_rows))
        end
        mrow
      end

      def visit_calculation(calc)
        mrow = el("mrow")
        mrow.add_child(mi("calc"))
        if calc.method || calc.basis
          mrow.add_child(named_bracket([calc.method, calc.basis].compact.join("/")))
        end
        unless calc.properties.empty?
          rows = calc.properties.map do |p|
            cells = [mi(p.title), mn(p.value)]
            cells << mi(p.units) if p.units
            cells
          end
          mrow.add_child(simple_table(rows))
        end
        mrow
      end

      def visit_z_matrix(zm)
        mrow = el("mrow")
        mrow.add_child(mi("zmatrix"))
        return mrow if zm.rows.empty?

        rows = zm.rows.map do |row|
          cells = [mi(row.atom)]
          cells << mi(row.ref1) << mn(row.distance) if row.ref1
          cells << mi(row.ref2) << mn(row.angle) if row.ref2
          cells << mi(row.ref3) << mn(row.dihedral) if row.ref3
          cells
        end
        mrow.add_child(simple_table(rows))
        mrow
      end

      def visit_adduct(adduct)
        mrow = el("mrow")
        adduct.components.each_with_index do |component, index|
          if index.positive?
            dot = el("mo")
            dot.add_child(@doc.create_text("·"))
            mrow.add_child(dot)
          end
          mrow.add_child(render_node(component))
        end
        mrow
      end

      # The free electron (grammar v0.12.0): `e` with the charge as a
      # superscript, mirroring the atom charge rendering.
      def visit_electron(electron)
        mrow = el("mrow")
        mrow.add_child(mn(electron.coefficient)) if electron.coefficient
        base = mi("e")
        super_node = charge_row(electron.charge) || mo(electron.charge)
        mrow.add_child(wrap_in_sup(base, super_node))
        mrow
      end

      # One half-cell: the species joined by the phase boundary `|`.
      def visit_half_cell(half_cell)
        mrow = el("mrow")
        half_cell.species.each_with_index do |species, index|
          mrow.add_child(mo("|")) if index.positive?
          mrow.add_child(render_node(species))
        end
        mrow
      end

      # The electrochemical cell: two half-cells joined by the salt
      # bridge `||`.
      def visit_cell(cell)
        mrow = el("mrow")
        mrow.add_child(render_node(cell.left))
        mrow.add_child(mo("||"))
        mrow.add_child(render_node(cell.right))
        mrow
      end

      def visit_mechanism(mech)
        mrow = el("mrow")
        mrow.add_child(mi("mechanism"))
        return mrow if mech.steps.empty? && mech.spectators.empty?

        rows = mech.steps.map { |s| [mi(s.label), mtext(s.reaction)] }
        mech.spectators.each { |sp| rows << [mi("spectator"), mtext(sp)] }
        mrow.add_child(simple_table(rows))
        mrow
      end

      def visit_opaque_cml(opaque)
        mtext("<!-- #{opaque.element_name} -->")
      end

      # -- Polymers and biologics (asciichem-ruby#353) ----------------
      #
      # Polymer repeat units typeset in bracket notation with the
      # degree of polymerization as a subscript (`[ … ]_n`); block
      # copolymers join their blocks with the adduct `·` connective.
      # Peptides and nucleic acids typeset as a sequence row in
      # chemical order (N→C / 5'→3', so a `C->N`/`3->5` spelling is
      # reversed) with terminal caps as end tokens.

      def visit_polymer(polymer)
        mrow = el("mrow")
        mrow.add_child(mi("polymer"))
        mrow.add_child(named_bracket(polymer.name)) if polymer.name
        fallback = polymer.params && polymer.params["n"]
        Array(polymer.blocks).each_with_index do |block, index|
          mrow.add_child(mo("·")) if index.positive?
          mrow.add_child(polymer_block_element(block, fallback))
        end
        mrow
      end

      def visit_polymer_block(block)
        polymer_block_element(block, nil)
      end

      def visit_peptide(peptide)
        sequence_construct("peptide", peptide.name, peptide.sequence_tokens)
      end

      def visit_nucleic_acid(node)
        sequence_construct("nucleic", node.name, node.sequence_tokens)
      end

      private

      # Symbol of the model attribute an XML child element name maps
      # to on a Mml class (e.g. "mstyle" => :mstyle_value), via the
      # lutaml-model XML mapping — no name-munging.
      def xml_element_attribute(klass, element_name)
        rule = klass.mappings_for(:xml).elements.find { |r| r.name == element_name }
        rule&.to
      end

      def render_node(node)
        node.accept(self)
      end

      def add_terms(parent, terms)
        terms.each_with_index do |term, index|
          parent.add_child(mo("+")) if index.positive?
          parent.add_child(render_node(term))
        end
      end

      def render_arrow(reaction)
        op = mo(reaction.arrow_entity)
        return op unless reaction.conditions

        above = reaction.conditions.above
        below = reaction.conditions.below
        return op unless above || below

        moverunder = el(above && below ? "munderover" : (above ? "mover" : "munder"))
        moverunder.add_child(op)
        moverunder.add_child(render_condition(above)) if above
        moverunder.add_child(render_condition(below)) if below
        moverunder
      end

      # Render a reaction-condition string. The condition is captured
      # as raw text by the grammar, but chemists expect `_N` and `^N`
      # patterns to render as proper sub/superscripts. We parse the
      # condition as AsciiChem and render it in-place with this same
      # formatter (no serialize/reparse round-trip, so no stray xmlns
      # or reset indentation). If the parse fails (e.g. the condition
      # is free-form prose), fall back to plain <mtext>.
      def render_condition(text)
        return mtext("") if text.nil? || text.empty?

        begin
          formula = AsciiChem.parse(text)
          mrow = el("mrow")
          formula.nodes.each { |n| mrow.add_child(render_node(n)) }
          mrow
        rescue AsciiChem::ParseError, AsciiChem::Error
          mtext(text)
        end
      end

      def wrap_in_sub(base, sub)
        msub = el("msub")
        msub.add_child(base)
        msub.add_child(sub)
        msub
      end

      def wrap_in_sup(base, sup)
        msup = el("msup")
        msup.add_child(base)
        msup.add_child(sup)
        msup
      end

      # -- Element factories ------------------------------------

      def el(name, attrs = {})
        element = @doc.create_element(name)
        attrs.each { |k, v| element[k.to_s] = v }
        element
      end

      def mi(content)
        e = el("mi", mathvariant: "normal")
        e.add_child(@doc.create_text(content.to_s))
        e
      end

      def mn(content)
        e = el("mn"); e.add_child(@doc.create_text(content.to_s)); e
      end

      def mo(content)
        e = el("mo"); e.add_child(@doc.create_text(content.to_s)); e
      end

      def mtext(content)
        e = el("mtext"); e.add_child(@doc.create_text(content.to_s)); e
      end

      # -- Beyond-formulas helpers -----------------------------------

      # Build `[content]` as <mrow><mo>[</mo>...<mo>]</mo></mrow>.
      # Used for construct names/labels (e.g. crystal[NaCl]).
      def named_bracket(content)
        mrow = el("mrow")
        mrow.add_child(mo("["))
        mrow.add_child(mtext(content))
        mrow.add_child(mo("]"))
        mrow
      end

      # Build a flat <mtable> from rows of cells. Each cell is an
      # existing MathML element (mi/mn/mo/mtext); they get wrapped in
      # <mtd>, the row in <mtr>. Empty input returns an empty <mrow>.
      def simple_table(rows)
        table = el("mtable")
        rows.each do |cells|
          tr = el("mtr")
          Array(cells).each { |c| tr.add_child(wrap_in_mtd(c)) }
          table.add_child(tr)
        end
        table
      end

      def wrap_in_mtd(cell)
        td = el("mtd")
        td.add_child(cell)
        td
      end

      # Build `[label, mn(value)]` pairs for the cell parameters that
      # are set on this Crystal. Uses Crystal#each_cell_param as the
      # single source of label and ordering truth.
      def cell_parameters(crystal)
        result = []
        crystal.each_cell_param(:mathml) { |label, value| result << [mi(label), mn(value)] }
        result
      end

      # The repeat-unit bracket `[ … ]` with the subscript (the block
      # count, else the polymer's n); `unknown` typesets as an
      # identifier, digits as a number.
      def polymer_block_element(block, fallback_subscript)
        bracket = el("mrow")
        bracket.add_child(mo("["))
        Array(block.nodes).each { |node| bracket.add_child(render_node(node)) }
        bracket.add_child(mo("]"))
        subscript = block.count || fallback_subscript
        return bracket unless subscript

        msub = el("msub")
        msub.add_child(bracket)
        msub.add_child(subscript_element(subscript))
        msub
      end

      def subscript_element(value)
        value.to_s.match?(/\A\d+\z/) ? mn(value) : mi(value)
      end

      # `<mrow><mi>kind</mi>[name]<mrow>token-token-…</mrow></mrow>`.
      def sequence_construct(keyword, name, tokens)
        mrow = el("mrow")
        mrow.add_child(mi(keyword))
        mrow.add_child(named_bracket(name)) if name
        mrow.add_child(sequence_row(tokens))
        mrow
      end

      def sequence_row(tokens)
        mrow = el("mrow")
        Array(tokens).each_with_index do |token, index|
          mrow.add_child(mo("-")) if index.positive?
          mrow.add_child(mtext(token))
        end
        mrow
      end
    end
  end
end

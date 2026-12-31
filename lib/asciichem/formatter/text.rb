# frozen_string_literal: true

module AsciiChem
  module Formatter
    # Renders a Model tree as canonical AsciiChem text. Round-trip
    # conformance: `AsciiChem.parse(s).to_text == s` for any conformant
    # `s`. The formatter is the canonicaliser — equivalent inputs map
    # to the same output.
    #
    # Canonicalisation rules (v1):
    # - Explicit subscript marker: `H_2`, not `H2`.
    # - Coefficient before molecule: `2H_2O`.
    # - Isotope binds to atom: `^14C` (no `{}` carrier).
    # - Charge is number-then-sign per IUPAC: `Ca^2+`.
    # - Oxidation state in roman numerals with parens: `Fe^(III)`.
    # - Group brackets preserved from input.
    # - Reaction arrows use the canonical ASCII spelling (`->`, `<-`,
    #   `<=>`, `<->`).
    class Text < Base
      def visit_formula(formula)
        formula.nodes.map { |n| render_node(n) }.join(" ")
      end

      def visit_molecule(molecule)
        prefix = molecule.coefficient.nil? || molecule.coefficient.empty? ? "" : molecule.coefficient.to_s
        stereo = molecule.stereo ? "(#{molecule.stereo_letter})-" : ""
        previous, @kekule = @kekule, Structure::Kekule.bond_kinds(molecule)
        body = molecule.nodes.map { |n| render_node(n) }.join
        @kekule = previous
        annotations = molecule_annotations(molecule)
        "#{stereo}#{prefix}#{body}#{phase_mark(molecule)}#{state_mark(molecule)}#{annotations}"
      end

      # The authored phase mark, whitespace-separated: `AgCl v` /
      # `AgCl ^`. The round-trip contract renders the glyph the
      # grammar reads, never the typeset arrow.
      def state_mark(molecule)
        molecule.state ? " #{Model::Molecule::GLYPHS.fetch(molecule.state)}" : ""
      end

      # The authored phase, tight to the units (the grammar's mhchem
      # form): `NaCl(aq)`. The round-trip contract renders the
      # spelling the grammar reads.
      def phase_mark(molecule)
        molecule.phase ? Model::Molecule::PHASE_SPELLINGS.fetch(molecule.phase) : ""
      end

      def molecule_annotations(molecule)
        parts = []
        molecule.names.each { |n| parts << %(@name("#{n.content}")) }
        molecule.identifiers.each { |i| parts << %(@#{i.convention}("#{i.value}")) }
        parts << %(@title("#{molecule.title}")) if molecule.title
        molecule.formulas.each { |f| parts << %(@formula("#{f.concise}")) if f.concise }
        molecule.labels.each { |l| parts << %(@label("#{l.value}")) if l.value }
        molecule.properties.each { |p| parts << %(@#{p.title}("#{p.value}")) if p.title && p.value }
        molecule.metadata.each { |m| parts << %(@meta("#{m.name}","#{m.content}")) }
        parts.empty? ? "" : " #{parts.join(" ")}"
      end

      def visit_atom(atom)
        parts = []
        parts << (":" * atom.lone_pairs) if atom.lone_pairs
        parts << "^#{atom.isotope}"        if atom.isotope
        parts << "_#{atom.atomic_number}"  if atom.atomic_number
        parts << atom.element
        parts << "_#{atom.subscript}"      if atom.subscript
        parts << "^#{atom.superscript}"    if atom.superscript
        parts << "^#{atom.charge}"         if atom.charge
        parts << "^(#{atom.oxidation_state})" if atom.oxidation_state
        parts << ("." * atom.radical_electrons) if atom.radical_electrons
        parts << atom.ring_closures.to_s if atom.ring_closures
        parts << atom_annotation(atom)
        parts.join
      end

      def atom_annotation(atom)
        parts = []
        if atom.x2 && atom.y2
          coord = "@(#{format_coord(atom.x2)},#{format_coord(atom.y2)}"
          coord << ",#{format_coord(atom.z2)}" if atom.z2
          parts << "#{coord})"
        end
        parts << "@#{atom.atom_parity}" if atom.atom_parity
        parts << "@#{atom.chirality}" if atom.chirality
        parts << "@m(#{atom.spin_multiplicity})" if atom.spin_multiplicity
        parts << %(@t("#{atom.atom_title}")) if atom.atom_title
        if atom.x_fract && atom.y_fract && atom.z_fract
          parts << "@f(#{format_coord(atom.x_fract)},#{format_coord(atom.y_fract)},#{format_coord(atom.z_fract)})"
        end
        parts << "@map(#{atom.atom_map})" if atom.atom_map
        parts.join
      end

      def format_coord(value)
        value == value.to_i ? value.to_i.to_s : value.to_s
      end

      def visit_group(group)
        body = group.nodes.map { |n| render_node(n) }.join
        suffix = group.multiplicity ? "_#{group.multiplicity}" : ""
        "#{group.open_char}#{body}#{group.close_char}#{suffix}"
      end

      def visit_bond(bond)
        # Directional single bonds spell the direction instead of the
        # plain dash (the round-trip contract: text re-parses to the
        # same model).
        return { up: '/', down: '\\' }.fetch(bond.direction) if bond.direction

        # Aromatic bonds render as their Kekulé projection when the
        # ring admits one (Structure::Kekule); odd rings keep the
        # aromatic glyph (the spec'd text loss, #188).
        return bond.ascii unless @kekule&.key?(bond)

        AsciiChem::Model::Bond::KINDS.fetch(@kekule[bond]).fetch(:ascii)
      end

      def visit_reaction(reaction)
        left = reaction.reactants.map { |n| render_node(n) }.join(" + ")
        right = reaction.products.map { |n| render_node(n) }.join(" + ")
        arrow = reaction.arrow_ascii
        conds = reaction.conditions
        return "#{left} #{arrow} #{right}" unless conds

        "#{left} #{arrow}#{condition_brackets(conds)} #{right}"
      end

      def visit_reaction_cascade(cascade)
        return "" if cascade.steps.empty?

        head = cascade.steps.first
        out = "#{render_terms(head.reactants)} #{render_arrow_with_conditions(head)} #{render_terms(head.products)}"
        cascade.steps.drop(1).each do |step|
          out += " #{render_arrow_with_conditions(step)} #{render_terms(step.products)}"
        end
        out
      end

      def visit_electron_configuration(ec)
        parts = ec.orbitals.map { |orb, occ| "#{orb}^#{occ}" }
        parts << ec.term_symbol.to_s if ec.term_symbol
        parts.join(" ")
      end

      def visit_embedded_math(em)
        "`#{em.source}`"
      end

      def visit_text(text)
        %("#{text.content}")
      end

      def visit_crystal(crystal)
        parts = ["crystal"]
        parts << "[#{crystal.name}]" if crystal.name
        params = []
        params << "a=#{crystal.a}" if crystal.a
        params << "b=#{crystal.b}" if crystal.b
        params << "c=#{crystal.c}" if crystal.c
        params << "alpha=#{crystal.alpha}" if crystal.alpha
        params << "beta=#{crystal.beta}" if crystal.beta
        params << "gamma=#{crystal.gamma}" if crystal.gamma
        params << "sg=#{crystal.spacegroup}" if crystal.spacegroup
        parts << "(#{params.join(',')})" unless params.empty?
        atom_strs = crystal.atoms.map { |a| render_node(a) }
        parts << "{#{atom_strs.join(' ')}}" unless atom_strs.empty?
        parts.join
      end

      def visit_spectrum(spectrum)
        parts = ["spectrum"]
        parts << "[#{spectrum.type}]" if spectrum.type
        params = spectrum.params.map { |k, v| "#{k}=#{v}" }.join(',')
        parts << "(#{params})" unless params.empty?
        peak_lines = spectrum.peaks.map do |peak|
          line = "#{peak.position}: #{peak.intensity}"
          line += " #{peak.multiplicity}" if peak.multiplicity
          line += %( "#{peak.assignment}") if peak.assignment
          line
        end
        unless peak_lines.empty?
          body = peak_lines.join("\n  ")
          parts << "{\n  #{body}\n}"
        end
        parts.join
      end

      def visit_calculation(calc)
        parts = ["calc"]
        params = []
        params << calc.method if calc.method
        params << calc.basis if calc.basis
        parts << "(#{params.join('/')})" unless params.empty?
        unless calc.properties.empty?
          lines = calc.properties.map do |p|
            line = "#{p.title}: #{p.value}"
            line += " #{p.units}" if p.units
            line
          end
          parts << "{\n  #{lines.join("\n  ")}\n}"
        end
        parts.join
      end

      def visit_z_matrix(zm)
        parts = ["zmatrix"]
        unless zm.rows.empty?
          lines = zm.rows.map do |row|
            tokens = [row.atom]
            tokens << row.ref1 << row.distance if row.ref1
            tokens << row.ref2 << row.angle if row.ref2
            tokens << row.ref3 << row.dihedral if row.ref3
            tokens.compact.join("  ")
          end
          parts << "{\n  #{lines.join("\n  ")}\n}"
        end
        parts.join
      end

      def visit_adduct(adduct)
    adduct.components.map { |c| render_node(c) }.join(" . ")
  end

  # The free electron (grammar v0.12.0): canonical `e^-` (`e` and
  # `e^+` normalise through the charge).
  def visit_electron(electron)
    "#{electron.coefficient}e^#{electron.charge}"
  end

  # One half-cell: the electrode and electrolyte joined by the phase
  # boundary `|`.
  def visit_half_cell(half_cell)
    half_cell.species.map { |s| render_node(s) }.join(" | ")
  end

  # The electrochemical cell: two half-cells joined by the salt bridge
  # `||`.
  def visit_cell(cell)
    "#{render_node(cell.left)} || #{render_node(cell.right)}"
  end

  def visit_mechanism(mech)
        parts = ["mechanism"]
        unless mech.steps.empty? && mech.spectators.empty?
          lines = mech.steps.map { |s| "#{s.label}: #{mechanism_step_text(s)}" }
          mech.spectators.each { |sp| lines << "spectator: #{sp}" }
          parts << "{\n  #{lines.join("\n  ")}\n}"
        end
        parts.join
      end

      # Reaction plus its electron-flow clauses in canonical form:
      # ` | flow: SRC > DST; SRC2 > DST2`.
      def mechanism_step_text(step)
        flows = step.flows
        return step.reaction if flows.nil? || flows.empty?

        arrows = flows.map { |f| "#{f.source} > #{f.target}" }.join('; ')
        "#{step.reaction} | flow: #{arrows}"
      end

      def visit_opaque_cml(opaque)
        %(<!-- opaque: #{opaque.element_name} -->)
      end

      def render_node(node)
        node.accept(self)
      end

      def render_terms(terms)
        terms.map { |n| render_node(n) }.join(" + ")
      end

      def render_arrow_with_conditions(reaction)
        arrow = reaction.arrow_ascii
        conds = reaction.conditions
        return arrow unless conds

        "#{arrow}#{condition_brackets(conds)}"
      end

      # A below-only condition keeps an empty above bracket: a single
      # `[below]` bracket parses as the above condition (#334).
      def condition_brackets(conds)
        above =
          if conds.above
            "[#{conds.above}]"
          elsif conds.below
            "[]"
          else
            ""
          end
        below = conds.below ? "[#{conds.below}]" : ""
        "#{above}#{below}"
      end
    end
  end
end

# frozen_string_literal: true

module AsciiChem
  module Formatter
    # Renders a Model tree as LaTeX, wrapped in `mhchem`'s `\ce{...}` at
    # the formula level only. Output requires `mhchem` in the LaTeX
    # preamble:
    #
    #   \\usepackage[version=4]{mhchem}
    #
    # Example: `H_2O` -> `\ce{H2O}`.
    class Latex < Base
      def initialize
        @inside_ce = false
      end

      def visit_formula(formula)
        within_ce { "\\ce{" + formula.nodes.map { |n| render_node(n) }.join + "}" }
      end

      def visit_molecule(molecule)
        prefix = blank?(molecule.coefficient) ? "" : molecule.coefficient.to_s
        stereo = molecule.stereo ? "(#{molecule.stereo_letter})-" : ""
        body = molecule.nodes.map { |n| render_node(n) }.join
        phase = phase_mark(molecule)
        state = state_mark(molecule)
        if @inside_ce
          "#{stereo}#{prefix}#{body}#{phase}#{state}"
        else
          "\\ce{#{stereo}#{prefix}#{body}#{phase}#{state}}"
        end
      end

      # mhchem's own output form for the phase mark.
      def state_mark(molecule)
        molecule.state ? (molecule.state == :precipitate ? "\\downarrow" : "\\uparrow") : ""
      end

      # The phase as upright text; the spelling carries no TeX-special
      # characters but rides \\text{} per the mhchem convention.
      def phase_mark(molecule)
        molecule.phase ? "\\text{#{Model::Molecule::PHASE_SPELLINGS.fetch(molecule.phase)}}" : ""
      end

      def visit_atom(atom)
        parts = []
        parts << (":" * atom.lone_pairs) if atom.lone_pairs
        parts << "^#{wrap(atom.isotope)}" if atom.isotope
        parts << "_#{wrap(atom.atomic_number)}" if atom.atomic_number
        parts << wrap(atom.element)
        parts << mhchem_subscript(atom.subscript) if atom.subscript
        if atom.charge
          parts << "^#{wrap(atom.charge)}"
        elsif atom.oxidation_state
          parts << "^{(#{wrap(atom.oxidation_state)})}"
        elsif atom.superscript
          parts << "^#{wrap(atom.superscript)}"
        end
        parts << ("." * atom.radical_electrons) if atom.radical_electrons
        parts << atom.ring_closures.to_s if atom.ring_closures
        parts.join
      end

      def visit_group(group)
        body = group.nodes.map { |n| render_node(n) }.join
        open, close = bracket_chars(group.bracket)
        suffix = group.multiplicity ? mhchem_subscript(group.multiplicity) : ""
        "#{open}#{body}#{close}#{suffix}"
      end

      def visit_bond(bond)
        case bond.kind
        when :single then "-"
        when :double then "="
        when :triple then "\\equiv{}"
        else bond.ascii
        end
      end

      def visit_reaction(reaction)
        left = reaction.reactants.map { |n| render_node(n) }.join(" + ")
        right = reaction.products.map { |n| render_node(n) }.join(" + ")
        arrow = arrow_for(reaction.arrow)
        conds = reaction.conditions
        return "#{left} #{arrow} #{right}" unless conds

        above = conditions_bracket(conds.above)
        below = conditions_bracket(conds.below)
        "#{left} #{arrow}#{above}#{below} #{right}"
      end

      def visit_reaction_cascade(cascade)
        return "" if cascade.steps.empty?

        head = cascade.steps.first
        out = head.reactants.map { |n| render_node(n) }.join(" + ")
        cascade.steps.each do |step|
          arrow = arrow_for(step.arrow)
          conds = step.conditions
          if conds
            above = conditions_bracket(conds.above)
            below = conditions_bracket(conds.below)
            out += " #{arrow}#{above}#{below}"
          else
            out += " #{arrow}"
          end
          out += " " + step.products.map { |n| render_node(n) }.join(" + ")
        end
        out
      end

      def visit_electron_configuration(ec)
        inner = ec.orbitals.map { |orb, occ| "#{wrap(orb)}^#{wrap(occ)}" }.join(" ")
        "\\ce{#{inner}}"
      end

      def visit_embedded_math(em)
        "$#{em.formula.to_latex}$"
      end

      def visit_text(text)
        text.content
      end

      # -- Beyond-formulas constructs --------------------------------
      #
      # Each renders as `\text{kind}[label]{ tabular body }` — clean
      # inline LaTeX that survives both pdflatex and xelatex. Avoids
      # mhchem's \ce{} for non-chemistry fields (cell params, peaks).

      def visit_crystal(crystal)
        parts = ["\\text{crystal}"]
        parts << "[#{wrap_latex(crystal.name)}]" if crystal.name
        cell_pairs = cell_pairs_for(crystal)
        parts << latex_tabular(cell_pairs) unless cell_pairs.empty?
        unless crystal.atoms.empty?
          rows = crystal.atoms.map { |a| [render_node(a)] }
          parts << latex_tabular(rows, columns: 1)
        end
        parts.join
      end

      def visit_spectrum(spectrum)
        parts = ["\\text{spectrum}"]
        parts << "[#{wrap_latex(spectrum.type)}]" if spectrum.type
        unless spectrum.params.empty?
          parts << latex_tabular(spectrum.params.to_a)
        end
        unless spectrum.peaks.empty?
          rows = spectrum.peaks.map do |peak|
            cells = [peak.position.to_s, peak.intensity.to_s]
            cells << peak.multiplicity.to_s if peak.multiplicity
            cells << %("#{peak.assignment}") if peak.assignment
            cells
          end
          parts << latex_tabular(rows)
        end
        parts.join
      end

      def visit_calculation(calc)
        parts = ["\\text{calc}"]
        if calc.method || calc.basis
          label = [calc.method, calc.basis].compact.join("/")
          parts << "[#{wrap_latex(label)}]"
        end
        unless calc.properties.empty?
          rows = calc.properties.map do |p|
            cells = [p.title.to_s, p.value.to_s]
            cells << p.units.to_s if p.units
            cells
          end
          parts << latex_tabular(rows)
        end
        parts.join
      end

      def visit_z_matrix(zm)
        parts = ["\\text{zmatrix}"]
        return parts.join if zm.rows.empty?

        rows = zm.rows.map do |row|
          cells = [row.atom.to_s]
          cells << row.ref1.to_s << row.distance.to_s if row.ref1
          cells << row.ref2.to_s << row.angle.to_s if row.ref2
          cells << row.ref3.to_s << row.dihedral.to_s if row.ref3
          cells
        end
        parts << latex_tabular(rows)
        parts.join
      end

      def visit_adduct(adduct)
        adduct.components.map { |c| render_node(c) }.join("\\cdot ")
      end

      # The free electron (grammar v0.12.0): mhchem's `e^-` inside
      # `\ce{...}` (the charge braced when it is not alphanumeric).
      def visit_electron(electron)
        prefix = blank?(electron.coefficient) ? "" : electron.coefficient.to_s
        "#{prefix}e^#{wrap(electron.charge)}"
      end

      def visit_half_cell(half_cell)
        half_cell.species.map { |s| render_node(s) }.join(" | ")
      end

      def visit_cell(cell)
        "#{render_node(cell.left)} || #{render_node(cell.right)}"
      end

      def visit_mechanism(mech)
        parts = ["\\text{mechanism}"]
        return parts.join if mech.steps.empty? && mech.spectators.empty?

        rows = mech.steps.map { |s| [s.label.to_s, s.reaction.to_s] }
        mech.spectators.each { |sp| rows << ["spectator", sp.to_s] }
        parts << latex_tabular(rows)
        parts.join
      end

      def visit_opaque_cml(opaque)
        "\\text{[opaque: #{opaque.element_name}]}"
      end

      # -- Polymers and biologics (asciichem-ruby#353) ----------------
      #
      # Polymer repeat units render as `[ … ]_{n}` with the adduct
      # `\cdot` connective between blocks; peptides and nucleic acids
      # render as a sequence row in chemical order with terminal caps.

      def visit_polymer(polymer)
        parts = ["\\text{polymer}"]
        parts << "[#{wrap_latex(polymer.name)}]" if polymer.name
        fallback = polymer.params && polymer.params["n"]
        units = Array(polymer.blocks).map do |block|
          body = Array(block.nodes).map { |node| render_node(node) }.join
          subscript = block.count || fallback
          sub = subscript ? "_{#{subscript}}" : ""
          "[#{body}]#{sub}"
        end
        parts << units.join("\\cdot ")
        parts.join
      end

      def visit_polymer_block(block)
        body = Array(block.nodes).map { |node| render_node(node) }.join
        sub = block.count ? "_{#{block.count}}" : ""
        "[#{body}]#{sub}"
      end

      def visit_peptide(peptide)
        sequence_construct("peptide", peptide.name, peptide.sequence_tokens)
      end

      def visit_nucleic_acid(node)
        sequence_construct("nucleic", node.name, node.sequence_tokens)
      end

      private

      def render_node(node)
        node.accept(self)
      end

      def within_ce
        prev = @inside_ce
        @inside_ce = true
        yield
      ensure
        @inside_ce = prev
      end

      # mhchem accepts bare digits after an element as subscripts. Use
      # bare form for digit-only values; brace form for anything else.
      def mhchem_subscript(value)
        s = value.to_s
        return s if s.match?(/\A\d+\z/)

        "_{#{s}}"
      end

      # mhchem accepts bare digits for multi-digit values (`^14`, `_12`).
      # Use braces only for non-digit values to keep output idiomatic.
      def wrap(value)
        s = value.to_s
        return s if s.match?(/\A[a-zA-Z0-9]+\z/)

        "{#{s}}"
      end

      def blank?(value)
        value.nil? || value.to_s.empty?
      end

      def bracket_chars(kind)
        case kind
        when :paren  then ["(", ")"]
        when :square then ["[", "]"]
        when :brace  then ["{", "}"]
        else ["(", ")"]
        end
      end

      def arrow_for(kind)
        case kind
        when :forward     then "->"
        when :reverse     then "<-"
        when :equilibrium then "<=>"
        when :donation    then "<=>+"
        when :removal     then "<=>-"
        when :resonance   then "<->"
        else "->"
        end
      end

      def conditions_bracket(value)
        return "" if value.nil? || value.to_s.empty?

        "[#{value}]"
      end

      # -- Beyond-formulas helpers -----------------------------------

      # Wrap content in \text{} if it contains spaces or special chars,
      # so tabular cells render cleanly in both pdflatex and xelatex.
      def wrap_latex(content)
        s = content.to_s
        return s if s.match?(/\A[a-zA-Z0-9+\-\/.*]+\z/)

        "\\text{#{s}}"
      end

      # Build a tabular environment from rows of cells. Column count
      # is the max row length (rows may be ragged, e.g. ZMatrix rows).
      def latex_tabular(rows, columns: nil)
        return "" if rows.nil? || rows.empty?

        cols = columns || rows.map { |r| Array(r).length }.max
        alignment = "l" * cols
        body = rows.map do |cells|
          padded = Array(cells).first(cols)
          padded.fill("", padded.length...cols)
          "#{padded.join(' & ')} \\\\"
        end.join("\n")
        "\\begin{tabular}{#{alignment}}\n#{body}\n\\end{tabular}"
      end

      # Cell parameter [label, value] pairs for a Crystal. Uses
      # Crystal#each_cell_param for single-source-of-truth labels
      # (LaTeX uses \\alpha for the Greek angle names).
      def cell_pairs_for(crystal)
        pairs = []
        crystal.each_cell_param(:latex) { |label, value| pairs << [label, value.to_s] }
        pairs
      end

      def sequence_construct(keyword, name, tokens)
        parts = ["\\text{#{keyword}}"]
        parts << "[#{wrap_latex(name)}]" if name
        parts << tokens.map { |token| wrap_latex(token) }.join("-")
        parts.join
      end
    end
  end
end

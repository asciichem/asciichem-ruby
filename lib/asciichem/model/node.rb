# frozen_string_literal: true

module AsciiChem
  module Model
    # Base class for every model node. Provides:
    #   - structural equality (class + declared attributes)
    #   - visitor dispatch (`accept`)
    #   - convenience formatter shortcuts (`to_mathml`, `to_text`, ...)
    #
    # Subclasses declare their comparable attributes by overriding
    # `value_attributes` (returns a hash of `{ name => value }`). This
    # avoids reflective instance-variable access and keeps equality
    # correct as fields are added.
    class Node
      def accept(visitor)
        visitor.public_send(:"visit_#{self.class.short_name}", self)
      rescue NoMethodError => e
        raise unless e.name == :"visit_#{self.class.short_name}"

        raise NotImplementedError,
              "#{visitor.class} does not implement visit_#{self.class.short_name}"
      end

      def ==(other)
        other.is_a?(self.class) && value_attributes == other.value_attributes
      end
      alias eql? ==

      def hash
        [self.class, value_attributes].hash
      end

      def to_mathml
        AsciiChem::Formatter.render(:mathml, self)
      end

      def to_text
        AsciiChem::Formatter.render(:text, self)
      end

      def to_html
        AsciiChem::Formatter.render(:html, self)
      end

      def to_latex
        AsciiChem::Formatter.render(:latex, self)
      end

      def to_omml
        AsciiChem::Formatter.render(:omml, self)
      end

      # JATS-compatible inline XML (alternatives with MathML and an
      # inline-graphic SVG data URI; disp-formula for reactions).
      def to_jats
        AsciiChem::Formatter.render(:jats, self)
      end

      def to_svg
        AsciiChem::Formatter.render(:svg, self)
      end

      # Structural SVG: 2D layout via elkrb for molecules, fractional-
      # coord projection for crystals. Falls back to linear Svg for
      # other constructs. Use this when you want a diagram instead of
      # a text-in-SVG rendering.
      def to_structural_svg
        AsciiChem::Formatter.render(:structural_svg, self)
      end

      def to_cml
        AsciiChem::Cml.from_asciichem(self)
      end

      # Canonical JSON wire form (asciichem-model v1). The Text
      # formatter canonicalises AsciiChem text; this canonicalises
      # the semantic model itself — the interchange format every
      # implementation must parse and emit.
      def to_model_json
        AsciiChem::WireAdapter.to_model_json(self)
      end

      # Deterministic SMILES for a Molecule (or dot-joined components
      # for a Formula). Raises for constructs with no SMILES form.
      def to_smiles
        AsciiChem::Smiles.write(self)
      end

      # Minimal CIF for a crystal (or a Formula containing crystals).
      def to_cif
        AsciiChem::Cif.write(self)
      end

      # Molfile V2000 for a Molecule. Authored coordinates win; a
      # deterministic 2D layout is computed otherwise.
      def to_molfile(name: nil)
        AsciiChem::Molfile.write(self, name: name)
      end

      # Subclasses override to expose the attributes that participate in
      # equality. Default: empty (so two bare Nodes are equal).
      def value_attributes
        {}
      end

      # Child nodes for traversal. Default: no children. Container
      # classes (Formula, Molecule, Group, Reaction, ReactionCascade)
      # override to expose their contents; leaves (Atom, Bond,
      # EmbeddedMath, Text) inherit the empty default.
      #
      # Used by Linter::Base#walk. Adding a new container class means
      # defining `children` on it — no edits to the linter.
      def children
        []
      end

      # Snake-case form of the class basename, used to derive the visitor
      # method (`Atom` -> `visit_atom`, `ElectronConfiguration` ->
      # `visit_electron_configuration`). Context, not global content:
      # memoised per Ractor so the string transformation runs once
      # per class per Ractor (a class-level memo is off-limits to
      # non-main Ractors).
      def self.short_name
        Context.fetch([:short_name, self]) do
          snake = name.split("::").last
                      .gsub(/([A-Z]+)([A-Z][a-z])/, '\1_\2')
                      .gsub(/([a-z\d])([A-Z])/, '\1_\2')
          snake.downcase.freeze
        end
      end

      # Human-readable label for linter diagnostics. Default: the
      # class basename with words separated by spaces
      # (`"Reaction Cascade"`, `"Electron Configuration"`).
      # Subclasses with identifying fields override (e.g. `Atom`
      # includes its element symbol). Keeping this on the model keeps
      # the linter OCP-clean — adding a new model class means
      # overriding the method on that class, not editing
      # `Linter::Diagnostic`'s case statement.
      def diagnostic_label
        self.class.short_name.split("_").map(&:capitalize).join(" ")
      end
    end
  end
end

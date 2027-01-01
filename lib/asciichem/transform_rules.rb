# frozen_string_literal: true

module AsciiChem
  # The transform's rules, backend-neutral: included by Transform
  # and by the PARG engine's Transform (the one engine,
  # opt-in engine is active. String class_eval so the nested builder
  # classes land as constants of the including class, unchanged.
  module TransformRules
    def self.included(base)
      base.class_eval <<~'RULES'
        # frozen_string_literal: true

      # Shared helpers for Builder classes. Each builder parses a raw
      # string captured by the grammar into typed model fields. The
      # strip_value helper normalises parslet's quirky representation
      # of "zero matches" (an empty array) into nil so the rest of the
      # builder logic can treat nil as "absent".
      module BuilderHelpers
        def strip_value(value)
          return nil if value.nil?
          return nil if value.is_a?(Array) && value.empty?
  
          s = value.to_s.strip
          s.empty? ? nil : s
        end

        # `a=1,b=2` pairs: trimmed, split at the first `=` (a later `=`
        # stays in the value), keys trimmed, empty keys skipped. A pair
        # without `=` keeps a nil value; `k=` keeps the empty string.
        def parse_params(str)
          return {} unless str

          str.split(',').each_with_object({}) do |pair, memo|
            key, val = pair.strip.split('=', 2)
            key = key&.strip
            next if key.nil? || key.empty?

            memo[key] = val&.strip
          end
        end

        # `key=value` params over a fixed key set (polymers and
        # biologics, grammar v0.14.0): trimmed, authored order kept,
        # every value required. An unknown key is a ParseError — never
        # silently dropped.
        def parse_named_params(str, kind:, allowed:)
          return {} unless str

          str.split(',').each_with_object({}) do |pair, memo|
            text = pair.strip
            next if text.empty?

            key, value = text.split('=', 2)
            key = key.to_s.strip
            if key.empty? || value.nil?
              raise AsciiChem::ParseError,
                    "#{kind} parameter #{text.inspect} must be written as key=value"
            end
            unless allowed.include?(key)
              raise AsciiChem::ParseError,
                    "#{kind} parameter #{key.inspect} is not supported " \
                    "(allowed: #{allowed.join(', ')})"
            end
            value = value.strip
            if value.empty?
              raise AsciiChem::ParseError, "#{kind} parameter #{key.inspect} has an empty value"
            end
            memo[key] = value
          end
        end
      end

      # -- top level --------------------------------------------------------
  
      rule(formula: subtree(:subtree)) do
        nodes = FormulaNormaliser.new(subtree).to_a
        Model::Formula.new(nodes: nodes)
      end
  
      # -- text -------------------------------------------------------------
  
      rule(text_run: simple(:text)) do
        Model::Text.new(content: TextNormaliser.strip_quotes(text.to_s))
      end
  
      rule(group_text_run: simple(:text)) do
        Model::Text.new(content: TextNormaliser.strip_quotes(text.to_s))
      end
  
      # -- embedded math ---------------------------------------------------
  
      rule(math_source: simple(:source)) do
        formula = Model::EmbeddedMath.parse_math(source)
        Model::EmbeddedMath.new(formula: formula, source: source.to_s)
      end
  
      # -- atoms -----------------------------------------------------------
      #
      # One rule covers every atom shape. The grammar wraps atoms in
      # `.as(:atom)`, so the transform sees `{ atom: { element:...,
      # isotope:..., subscript:..., superscript:..., lone_pairs:...,
      # radical_electrons:... } }` with any of the optional keys absent.
      # AtomBuilder.from_parse_tree normalises the variations.
      rule(atom: subtree(:attrs)) do
        AtomBuilder.from_parse_tree(attrs).build
      end
  
      # -- bonds ------------------------------------------------------------
  
      rule(direction_up: simple(:_u))   { Model::Bond.new(kind: :single, direction: :up) }
      rule(direction_down: simple(:_d)) { Model::Bond.new(kind: :single, direction: :down) }
      rule(quadruple: simple(:_q)) { Model::Bond.new(kind: :quadruple) }
      rule(triple: simple(:_t))    { Model::Bond.new(kind: :triple) }
      rule(wedge: simple(:_w))     { Model::Bond.new(kind: :wedge) }
      rule(hash: simple(:_h))      { Model::Bond.new(kind: :hash) }
      rule(dative: simple(:_d))    { Model::Bond.new(kind: :dative) }
      rule(wavy: simple(:_wv))     { Model::Bond.new(kind: :wavy) }
      rule(double: simple(:_d2))   { Model::Bond.new(kind: :double) }
      rule(single: simple(:_s))    { Model::Bond.new(kind: :single) }
  
      # -- molecules -------------------------------------------------------
  
      rule(stereo: simple(:letter),
           coefficient: subtree(:coef),
           units: subtree(:units)) do
        Model::Molecule.new(
          coefficient: CoefficientNormaliser.new(coef).to_s,
          nodes: Array(units),
          stereo: StereoNormaliser.normalise(letter)
        )
      end
  
      rule(stereo: simple(:letter), units: subtree(:units)) do
        Model::Molecule.new(
          nodes: Array(units),
          stereo: StereoNormaliser.normalise(letter)
        )
      end
  
      rule(coefficient: subtree(:coef), units: subtree(:units)) do
        Model::Molecule.new(
          coefficient: CoefficientNormaliser.new(coef).to_s,
          nodes: Array(units)
        )
      end
  
      rule(units: subtree(:units)) do
        Model::Molecule.new(nodes: Array(units))
      end

      # The molecule-level state mark (grammar v0.7.0): `AgCl v`
      # precipitates, `AgCl ^` is gas. The registry maps the authored
      # glyph to the semantic state the model carries.
      rule(stereo: simple(:letter),
           coefficient: subtree(:coef),
           units: subtree(:units),
           state: simple(:state)) do
        Model::Molecule.new(
          coefficient: CoefficientNormaliser.new(coef).to_s,
          nodes: Array(units),
          stereo: StereoNormaliser.normalise(letter),
          state: Model::Molecule::STATES.fetch(state)
        )
      end

      rule(stereo: simple(:letter), units: subtree(:units), state: simple(:state)) do
        Model::Molecule.new(
          nodes: Array(units),
          stereo: StereoNormaliser.normalise(letter),
          state: Model::Molecule::STATES.fetch(state)
        )
      end

      rule(coefficient: subtree(:coef), units: subtree(:units), state: simple(:state)) do
        Model::Molecule.new(
          coefficient: CoefficientNormaliser.new(coef).to_s,
          nodes: Array(units),
          state: Model::Molecule::STATES.fetch(state)
        )
      end

      rule(units: subtree(:units), state: simple(:state)) do
        Model::Molecule.new(nodes: Array(units),
                            state: Model::Molecule::STATES.fetch(state))
      end
  

      # The molecule-level phase (grammar v0.11.0): `NaCl(aq)` — the
      # tight parenthesised spelling maps through PHASES to the
      # semantic phase the model carries.
      rule(stereo: simple(:letter),
           coefficient: subtree(:coef),
           units: subtree(:units),
           phase: simple(:phase)) do
        Model::Molecule.new(
          coefficient: CoefficientNormaliser.new(coef).to_s,
          nodes: Array(units),
          stereo: StereoNormaliser.normalise(letter),
          phase: Model::Molecule::PHASES.fetch(phase)
        )
      end

      rule(stereo: simple(:letter), units: subtree(:units), phase: simple(:phase)) do
        Model::Molecule.new(
          nodes: Array(units),
          stereo: StereoNormaliser.normalise(letter),
          phase: Model::Molecule::PHASES.fetch(phase)
        )
      end

      rule(coefficient: subtree(:coef), units: subtree(:units), phase: simple(:phase)) do
        Model::Molecule.new(
          coefficient: CoefficientNormaliser.new(coef).to_s,
          nodes: Array(units),
          phase: Model::Molecule::PHASES.fetch(phase)
        )
      end

      rule(units: subtree(:units), phase: simple(:phase)) do
        Model::Molecule.new(nodes: Array(units),
                            phase: Model::Molecule::PHASES.fetch(phase))
      end

      rule(stereo: simple(:letter),
           coefficient: subtree(:coef),
           units: subtree(:units),
           phase: simple(:phase),
           state: simple(:state)) do
        Model::Molecule.new(
          coefficient: CoefficientNormaliser.new(coef).to_s,
          nodes: Array(units),
          stereo: StereoNormaliser.normalise(letter),
          phase: Model::Molecule::PHASES.fetch(phase),
          state: Model::Molecule::STATES.fetch(state)
        )
      end

      rule(stereo: simple(:letter), units: subtree(:units), phase: simple(:phase), state: simple(:state)) do
        Model::Molecule.new(
          nodes: Array(units),
          stereo: StereoNormaliser.normalise(letter),
          phase: Model::Molecule::PHASES.fetch(phase),
          state: Model::Molecule::STATES.fetch(state)
        )
      end

      rule(coefficient: subtree(:coef), units: subtree(:units), phase: simple(:phase), state: simple(:state)) do
        Model::Molecule.new(
          coefficient: CoefficientNormaliser.new(coef).to_s,
          nodes: Array(units),
          phase: Model::Molecule::PHASES.fetch(phase),
          state: Model::Molecule::STATES.fetch(state)
        )
      end

      rule(units: subtree(:units), phase: simple(:phase), state: simple(:state)) do
        Model::Molecule.new(nodes: Array(units),
                            phase: Model::Molecule::PHASES.fetch(phase),
                            state: Model::Molecule::STATES.fetch(state))
      end

      # -- adducts ---------------------------------------------------------

      # The middle-dot connective (grammar v0.9.0): the adduct wrapper
      # carries the lead molecule plus each dot-separated component;
      # the components' molecules arrive built (parslet bottom-up),
      # their dot capture is semantics-free.
      rule(molecule: simple(:mol), components: subtree(:comps)) do
        # The adduct wrapper pops in the tree adapter (WRAPPERS); the
        # lead molecule arrives built, the components' molecules too.
        parts = [mol] + Array(comps).map { |c| c.is_a?(Hash) ? c[:molecule] : c }
        Model::Adduct.new(components: parts)
      end

      # -- the free electron (grammar v0.12.0) -----------------------------

      # `e^-` — the charge superscript is optional (bare `e` normalises
      # to the canonical `e^-`), `e^+` is the positive partner and a
      # leading coefficient carries the count (`2e^-`).
      rule(electron: subtree(:attrs)) do
        hash = attrs.is_a?(Hash) ? attrs : {}
        Model::Electron.new(
          coefficient: CoefficientNormaliser.new(hash[:coefficient]).to_s,
          charge: hash[:charge].nil? || hash[:charge].to_s.empty? ? '-' : hash[:charge].to_s
        )
      end

      # -- electrochemical cells (grammar v0.12.0) -------------------------

      # A half-cell: the electrode molecule plus each `|`-separated
      # species, in author order (the boundary capture is
      # semantics-free, as the adduct's dot).
      rule(half_cell: subtree(:data)) do
        hash = data.is_a?(Hash) ? data : {}
        first = hash[:molecule]
        rest = Array(hash[:rest]).map { |entry| entry.is_a?(Hash) ? entry[:molecule] : entry }
        Model::HalfCell.new(species: ([first] + rest).compact)
      end

      # The cell: the two half-cells joined by the salt bridge `||`.
      rule(cell: subtree(:data)) do
        hash = data.is_a?(Hash) ? data : {}
        Model::Cell.new(left: hash[:left], right: hash[:right])
      end

      # -- annotated molecules -------------------------------------------
      #
      # An annotated molecule wraps a built Model::Molecule with
      # `@key("value")` metadata annotations. The grammar produces
      # `{ mol: <Molecule>, annotations: [{ann_type:, ann_value:}, ...] }`.
      # The transform receives the already-built Molecule (parslet
      # transforms bottom-up) and applies the annotations.
  
      rule(mol: simple(:mol), annotations: subtree(:anns)) do
        AnnotationApplicator.new(mol, Array(anns)).apply
        mol
      end

      # -- the standalone structure reference -----------------------------
      #
      # `@smiles("...")` standing alone is an ingest edge (the same
      # posture as the CLI's input modes): the annotation carries the
      # structure in, the model is the molecule this runtime's own
      # SMILES reader produces. The attached form
      # (`molecule @smiles(...)`) never reaches this rule — there the
      # value rides AnnotationApplicator as the identifier annotation
      # it has always been.
      rule(structure_reference: subtree(:ref)) do
        type = ref[:ref_type].to_s
        value = TextNormaliser.strip_quotes(ref[:ref_value].to_s)
        unless type == 'smiles'
          raise ParseError,
                "the structure reference carries no #{type} source yet " \
                '(v1 carries smiles)'
        end
        formula = AsciiChem::Smiles.parse(value)
        if formula.nodes.length != 1
          raise ParseError,
                'the structure reference carries one connected structure ' \
                '(write dot-disconnected components as separate references)'
        end
        formula.nodes.first
      end
  
      # -- groups ----------------------------------------------------------
  
      rule(open_bracket: simple(:open),
           group_nodes: subtree(:nodes),
           close_bracket: simple(:_close),
           multiplicity: subtree(:mult)) do
        Model::Group.new(
          nodes: Array(nodes),
          multiplicity: MultiplicityNormaliser.new(mult).to_s,
          bracket: Group.bracket_kind(open.to_s)
        )
      end
  
      # -- reactions -------------------------------------------------------
  
      rule(reactants: subtree(:reactants),
           arrow: subtree(:arrow),
           products: subtree(:products)) do
        ReactionBuilder.new(reactants, arrow, products).build
      end
  
      # -- reaction cascades ------------------------------------------------
      #
      # The grammar wraps a chain in `{ cascade: { first: <Reaction>,
      # arrow:..., products:... (repeated) } }`. Fold into a single
      # ReactionCascade with steps[0] = first and each subsequent step
      # built from the previous step's products as reactants.
  
      rule(cascade: subtree(:data)) do
        CascadeBuilder.new(data).build
      end
  
      # -- electron configuration ------------------------------------------
  
      # Inner rule: each `{orbital:..., occupancy:...}` hash becomes a
      # `[orbital, occupancy]` string pair. The outer rule then collects
      # these into an ElectronConfiguration.
      rule(orbital: simple(:orb), occupancy: simple(:occ)) do
        [orb.to_s, occ.to_s]
      end
  
      rule(electron_config: subtree(:raw_pairs)) do
        pairs = Array(raw_pairs).map { |pair| Array(pair) }
        Model::ElectronConfiguration.new(orbitals: pairs)
      end
  
      # -- crystals -------------------------------------------------------
      #
      # Grammar captures crystal_name, crystal_params, and crystal_body
      # as optional strings. CrystalBuilder parses them into the model.
  
      rule(crystal_node: subtree(:data)) do
        hash = data.is_a?(Hash) ? data : {}
        CrystalBuilder.new(
          hash[:crystal_name],
          hash[:crystal_params],
          hash[:crystal_body]
        ).build
      end
  
      # -- spectra --------------------------------------------------------
  
      rule(spectrum_node: subtree(:data)) do
        hash = data.is_a?(Hash) ? data : {}
        SpectrumBuilder.new(
          hash[:spectrum_type],
          hash[:spectrum_params],
          hash[:spectrum_body]
        ).build
      end
  
      # -- computational chemistry ----------------------------------------
  
      rule(calc_node: subtree(:data)) do
        hash = data.is_a?(Hash) ? data : {}
        CalculationBuilder.new(hash[:calc_params], hash[:calc_body]).build
      end
  
      # -- Z-Matrix -------------------------------------------------------
  
      rule(zmatrix_node: subtree(:data)) do
        hash = data.is_a?(Hash) ? data : {}
        ZMatrixBuilder.new(hash[:zmatrix_body]).build
      end
  
      # -- reaction mechanisms --------------------------------------------
  
      rule(mechanism_node: subtree(:data)) do
        hash = data.is_a?(Hash) ? data : {}
        MechanismBuilder.new(hash[:mechanism_body]).build
      end

      # -- polymers and biologics (grammar v0.14.0) -----------------------

      rule(polymer_node: subtree(:data)) do
        hash = data.is_a?(Hash) ? data : {}
        PolymerBuilder.new(
          hash[:polymer_name],
          hash[:polymer_params],
          hash[:polymer_body]
        ).build
      end

      rule(peptide_node: subtree(:data)) do
        hash = data.is_a?(Hash) ? data : {}
        PeptideBuilder.new(
          hash[:peptide_name],
          hash[:peptide_params],
          hash[:peptide_body]
        ).build
      end

      rule(nucleic_node: subtree(:data)) do
        hash = data.is_a?(Hash) ? data : {}
        NucleicBuilder.new(
          hash[:nucleic_name],
          hash[:nucleic_params],
          hash[:nucleic_body]
        ).build
      end
  
      # -- internal helpers ------------------------------------------------
  
      # Builds a Crystal from parsed grammar captures. The grammar
      # captures the name, params, and body as raw strings; this class
      # parses them into the model fields.
      class CrystalBuilder
        include BuilderHelpers
  
        def initialize(name, params_str, body_str)
          @name = strip_value(name)
          @params_str = strip_value(params_str)
          @body_str = strip_value(body_str)
        end
  
        def build
          params = parse_params(@params_str)
          atoms = parse_atoms(@body_str)
          Model::Crystal.new(
            name: @name,
            a: params['a'],
            b: params['b'],
            c: params['c'],
            alpha: params['alpha'],
            beta: params['beta'],
            gamma: params['gamma'],
            spacegroup: params['sg'],
            atoms: atoms
          )
        end
  
        private

        def parse_atoms(str)
          return [] unless str

          formula = AsciiChem.parse(str)
          formula.nodes.flat_map do |node|
            next [] unless node.is_a?(Model::Molecule)
  
            node.nodes.select { |n| n.is_a?(Model::Atom) }
          end
        end
      end
  
      # Builds a Spectrum from parsed grammar captures. Parses peak
      # lines from the body string.
      class SpectrumBuilder
        include BuilderHelpers
  
        def initialize(type_str, params_str, body_str)
          @type = strip_value(type_str)
          @params_str = strip_value(params_str)
          @body_str = strip_value(body_str)
        end
  
        def build
          Model::Spectrum.new(
            type: @type,
            params: parse_params(@params_str),
            peaks: parse_peaks(@body_str)
          )
        end
  
        private

        def parse_peaks(str)
          return [] unless str
  
          validate_peaks(str)
          str.split("\n").filter_map { |line| parse_peak(line.strip) }
        end
  
        def validate_peaks(str)
          str.split("\n").each_with_index do |line, idx|
            stripped = line.strip
            next if stripped.empty?
            next if stripped.include?(':')
  
            raise AsciiChem::ParseError,
                  "spectrum peak on line #{idx + 1} is missing ':' separator: #{stripped.inspect}"
          end
        end
  
        def parse_peak(line)
          return nil if line.empty?
  
          assignment = nil
          match = line.match(/"([^"]*)"/)
          if match
            assignment = match[1]
            line = line.sub(/"[^"]*"/, '').strip
          end
  
          pos, rest = line.split(':', 2)
          tokens = rest&.strip&.split(/\s+/) || []
  
          Model::Spectrum::Peak.new(
            position: pos&.strip,
            intensity: tokens[0],
            multiplicity: tokens[1],
            assignment: assignment
          )
        end
      end
  
      # Builds a Calculation from grammar captures.
      # Params: "method/basis" string. Body: key-value lines.
      class CalculationBuilder
        include BuilderHelpers
        def initialize(params_str, body_str)
          @params_str = strip_value(params_str)
          @body_str = strip_value(body_str)
        end
  
        def build
          method, basis = parse_method_basis(@params_str)
          Model::Calculation.new(
            method: method,
            basis: basis,
            properties: parse_properties(@body_str)
          )
        end
  
        private
  
        def parse_method_basis(str)
          return [nil, nil] unless str
  
          parts = str.split('/', 2)
          [parts[0]&.strip, parts[1]&.strip]
        end
  
        def parse_properties(str)
          return [] unless str
  
          validate_properties(str)
          str.split("\n").filter_map do |line|
            line = line.strip
            next nil if line.empty?
  
            key, rest = line.split(':', 2)
            next nil unless key
  
            tokens = rest&.strip&.split(/\s+/) || []
            Model::Calculation::Property.new(
              title: key.strip,
              value: tokens[0],
              units: tokens[1]
            )
          end
        end
  
        def validate_properties(str)
          str.split("\n").each_with_index do |line, idx|
            stripped = line.strip
            next if stripped.empty?
            next if stripped.include?(':')
  
            raise AsciiChem::ParseError,
                  "calculation property on line #{idx + 1} is missing ':' separator: #{stripped.inspect}"
          end
        end
      end
  
      # Builds a ZMatrix from grammar captures.
      # Each body line: atom [ref1 distance] [ref2 angle] [ref3 dihedral]
      class ZMatrixBuilder
        include BuilderHelpers
        def initialize(body_str)
          @body_str = strip_value(body_str)
        end
  
        def build
          Model::ZMatrix.new(rows: parse_rows(@body_str))
        end
  
        private
  
        def parse_rows(str)
          return [] unless str
  
          str.split("\n").filter_map { |line| parse_row(line.strip) }
        end
  
        def parse_row(line)
          return nil if line.empty?
  
          tokens = line.split(/\s+/)
          Model::ZMatrix::ZRow.new(
            atom: tokens[0],
            ref1: tokens[1],
            distance: tokens[2],
            ref2: tokens[3],
            angle: tokens[4],
            ref3: tokens[5],
            dihedral: tokens[6]
          )
        end
      end
  
      # Builds a Mechanism from grammar captures.
      # Each body line: key: value (step1: reaction, spectator: ion)
      class MechanismBuilder
        include BuilderHelpers
        def initialize(body_str)
          @body_str = strip_value(body_str)
        end
  
        def build
          steps = []
          spectators = []
          parse_entries(@body_str).each do |key, value|
            if key == 'spectator'
              spectators.concat(value.split(/\s+/).map(&:strip))
            else
              reaction, flows = split_flows(key, value)
              steps << Model::Mechanism::Step.new(label: key, reaction: reaction, flows: flows)
            end
          end
          Model::Mechanism.new(steps: steps, spectators: spectators)
        end

        private

        # A step value is its reaction, optionally followed by
        # `| flow: SOURCE > TARGET` clauses (semicolon-separated).
        # Unknown clause kinds are rejected, never dropped.
        def split_flows(label, value)
          clauses = value.split('|').map(&:strip)
          reaction = clauses.shift
          flows = clauses.flat_map { |clause| parse_flow_clause(label, clause) }
          [reaction, flows]
        end

        def parse_flow_clause(label, clause)
          kind, payload = clause.split(':', 2)
          unless kind&.strip == 'flow' && payload
            raise AsciiChem::ParseError,
                  "mechanism step #{label.inspect} has an unknown clause: #{clause.inspect} " \
                  '(supported: "flow: SOURCE > TARGET")'
          end

          payload.split(';').map(&:strip).reject(&:empty?).map do |arrow|
            source, target = arrow.split('>', 2).map(&:strip)
            if source.nil? || target.nil? || source.empty? || target.empty?
              raise AsciiChem::ParseError,
                    "mechanism step #{label.inspect} has a malformed flow: #{arrow.inspect} " \
                    '(expected "SOURCE > TARGET")'
            end

            source_text, source_map = parse_flow_endpoint(source)
            target_text, target_map = parse_flow_endpoint(target)
            Model::Mechanism::Flow.new(
              source: source_text, target: target_text,
              source_map: source_map, target_map: target_map
            )
          end
        end

        # `:N` is an atom-map reference (digit string); any other
        # endpoint stays verbatim.
        def parse_flow_endpoint(text)
          match = /\A:(\d+)\z/.match(text)
          match ? [":#{match[1]}", match[1]] : [text, nil]
        end
  
        def parse_entries(str)
          return [] unless str
  
          validate_entries(str)
          str.split("\n").filter_map do |line|
            line = line.strip
            next nil if line.empty?
  
            key, val = line.split(':', 2)
            next nil unless key && val
  
            [key.strip, val.strip]
          end
        end
  
        def validate_entries(str)
          str.split("\n").each_with_index do |line, idx|
            stripped = line.strip
            next if stripped.empty?
            next if stripped.include?(':')
  
            raise AsciiChem::ParseError,
                  "mechanism entry on line #{idx + 1} is missing ':' separator: #{stripped.inspect}"
          end
        end
      end
  
      # Builds a Polymer from grammar captures (grammar v0.14.0).
      # Params are `key=value` pairs over the authorable parameter set;
      # the body is either one repeat-unit fragment (parsed as
      # AsciiChem) or a `block[Name](n=Count){...}` list joined by the
      # ` . ` adduct connective at brace depth 0.
      class PolymerBuilder
        include BuilderHelpers

        ALLOWED_PARAMS = %w[n head tail dispersity tacticity type ratio].freeze
        BLOCK_PATTERN = /\Ablock(?:\[([^\]]*)\])?(?:\(([^)]*)\))?\{(.*)\}\z/m
        BLOCK_SEPARATOR = " . "

        def initialize(name_str, params_str, body_str)
          @name = strip_value(name_str)
          @params_str = strip_value(params_str)
          @body_str = strip_value(body_str)
        end

        def build
          Model::Polymer.new(
            name: @name,
            params: parse_named_params(@params_str, kind: "polymer", allowed: ALLOWED_PARAMS),
            blocks: parse_blocks(@body_str)
          )
        end

        private

        def parse_blocks(str)
          if str.nil?
            raise AsciiChem::ParseError,
                  "polymer body is required: give a repeat unit or block[...] list"
          end

          body = str.strip
          return parse_block_list(body) if body.start_with?("block")

          [Model::PolymerBlock.new(name: nil, count: nil, nodes: repeat_unit_nodes(body))]
        end

        def repeat_unit_nodes(body)
          if body.empty?
            raise AsciiChem::ParseError, "polymer repeat unit is empty"
          end

          AsciiChem.parse(body).nodes
        end

        def parse_block_list(body)
          split_blocks(body).map { |part| parse_block(part) }
        end

        # Split the block list on the ` . ` connective only at brace
        # depth 0, so a repeat unit's own braces never split a block.
        def split_blocks(body)
          parts = []
          depth = 0
          start = 0
          index = 0
          while index < body.length
            char = body[index]
            if char == "{"
              depth += 1
            elsif char == "}"
              depth -= 1
            elsif depth.zero? && body[index, BLOCK_SEPARATOR.length] == BLOCK_SEPARATOR
              parts << body[start...index].strip
              index += BLOCK_SEPARATOR.length
              start = index
              next
            end
            index += 1
          end
          parts << body[start..].strip
          if parts.any?(&:empty?)
            raise AsciiChem::ParseError, "polymer block list has an empty block"
          end

          parts
        end

        def parse_block(part)
          match = BLOCK_PATTERN.match(part)
          unless match
            raise AsciiChem::ParseError,
                  "malformed polymer block #{part.inspect} " \
                  "(expected block[NAME](n=COUNT){REPEAT UNIT})"
          end

          Model::PolymerBlock.new(
            name: strip_value(match[1]),
            count: parse_block_count(match[2]),
            nodes: repeat_unit_nodes(match[3].strip)
          )
        end

        # Block params: only `n=<count>` is supported (the linter
        # validates the count value); any other key is rejected.
        def parse_block_count(str)
          str = strip_value(str)
          return nil if str.nil?

          count = nil
          parse_params(str).each do |key, value|
            unless key == "n"
              raise AsciiChem::ParseError,
                    "polymer block parameter #{key.inspect} is not supported (allowed: n)"
            end
            if value.nil? || value.empty?
              raise AsciiChem::ParseError, "polymer block parameter \"n\" has no value"
            end

            count = value
          end
          count
        end
      end

      # Builds a Peptide from grammar captures (grammar v0.14.0).
      # Parameters: direction (N->C default, or C->N), N and C terminal
      # caps. The body is a `-`-separated residue sequence; prefix
      # modifiers (`D-Ala`, `Ac-Ala`) and suffix modifiers (`Ala-NH2`)
      # become each residue's `modification`.
      class PeptideBuilder
        include BuilderHelpers

        ALLOWED_PARAMS = %w[direction N C].freeze

        def initialize(name_str, params_str, body_str)
          @name = strip_value(name_str)
          @params_str = strip_value(params_str)
          @body_str = strip_value(body_str)
        end

        def build
          params = parse_named_params(@params_str, kind: "peptide", allowed: ALLOWED_PARAMS)
          direction = params["direction"] || Model::Peptide::DEFAULT_DIRECTION
          unless Model::Peptide::DIRECTIONS.include?(direction)
            raise AsciiChem::ParseError,
                  "peptide direction #{direction.inspect} is not supported " \
                  "(allowed: #{Model::Peptide::DIRECTIONS.join(', ')})"
          end

          Model::Peptide.new(
            name: @name,
            direction: direction,
            n_cap: params["N"],
            c_cap: params["C"],
            residues: parse_residues(@body_str)
          )
        end

        private

        def parse_residues(str)
          if str.nil?
            raise AsciiChem::ParseError,
                  "peptide body is required: give a residue sequence"
          end

          tokens = str.split("-", -1).each_with_index.map do |raw, index|
            token = raw.strip
            if token.empty?
              raise AsciiChem::ParseError,
                    "peptide sequence has an empty residue token (position #{index + 1})"
            end

            token
          end

          residues = []
          pending_prefix = nil
          tokens.each_with_index do |token, index|
            pending_prefix = consume_token(token, tokens[index + 1], residues, pending_prefix)
          end
          if pending_prefix
            raise AsciiChem::ParseError,
                  "peptide residue modifier #{pending_prefix.inspect} has no residue"
          end
          raise AsciiChem::ParseError, "peptide sequence is empty" if residues.empty?

          residues
        end

        # A one-letter residue token maps to its canonical three-letter
        # code. `D` and `L` double as prefix modifiers, so they are
        # resolved in {#consume_token} before reaching this lookup.
        def residue_code(token)
          return token if Model::Peptide::RESIDUE_CODES.include?(token)

          Model::Peptide::ONE_LETTER_CODES[token]
        end

        def residue_token?(token)
          !token.nil? && !residue_code(token).nil?
        end

        def consume_token(token, next_token, residues, pending_prefix)
          if pending_prefix
            if (code = residue_code(token))
              residues << Model::PeptideResidue.new(code: code, modification: pending_prefix)
              nil
            elsif Model::Peptide::PREFIX_MODIFIERS.include?(token)
              raise AsciiChem::ParseError,
                    "peptide residue modifier #{pending_prefix.inspect} " \
                    "has no residue before #{token.inspect}"
            elsif Model::Peptide::SUFFIX_MODIFIERS.include?(token)
              attach_suffix(residues, token)
              pending_prefix
            else
              raise_unknown_residue(token)
            end
          elsif prefix_modifier_token?(token, next_token)
            token
          elsif (code = residue_code(token))
            residues << Model::PeptideResidue.new(code: code, modification: nil)
            nil
          elsif Model::Peptide::SUFFIX_MODIFIERS.include?(token)
            attach_suffix(residues, token)
            nil
          else
            raise_unknown_residue(token)
          end
        end

        # One-letter `D` and `L` are both amino-acid codes (Asp, Leu)
        # and prefix modifiers. A modifier reading wins only when the
        # next token is a three-letter residue token (`D-Ala`) or
        # another prefix modifier (`D-Ac-Ala`), preserving the existing
        # modifier syntax; before a one-letter residue token (or at the
        # end) the token is the one-letter residue, so one-letter
        # sequences may use D and L freely (`D-A-G` is Asp-Ala-Gly).
        def prefix_modifier_token?(token, next_token)
          return false unless Model::Peptide::PREFIX_MODIFIERS.include?(token)
          return true unless Model::Peptide::ONE_LETTER_CODES.key?(token)

          Model::Peptide::RESIDUE_CODES.include?(next_token) ||
            Model::Peptide::PREFIX_MODIFIERS.include?(next_token)
        end

        def raise_unknown_residue(token)
          raise AsciiChem::ParseError,
                "unknown peptide residue #{token.inspect} " \
                "(expected a three-letter IUPAC code such as Ala, Gly, Ser, " \
                "a one-letter code such as A, G, S, " \
                "or a modifier #{(Model::Peptide::PREFIX_MODIFIERS + Model::Peptide::SUFFIX_MODIFIERS).join(', ')})"
        end

        def attach_suffix(residues, token)
          previous = residues.last
          if previous.nil?
            raise AsciiChem::ParseError,
                  "peptide suffix modifier #{token.inspect} has no preceding residue"
          end
          if previous.modification
            raise AsciiChem::ParseError,
                  "peptide residue #{previous.code} already carries modification " \
                  "#{previous.modification.inspect}; cannot also attach suffix #{token.inspect}"
          end

          previous.modification = token
        end
      end

      # Builds a NucleicAcid from grammar captures (grammar v0.14.0).
      # Parameters: direction (5->3 default, or 3->5), N and C terminal
      # caps. The body is a `-`-separated base sequence; `C(m6A)` carries
      # a modified-nucleoside modifier. The alphabet kind (DNA or RNA)
      # comes from the name when it declares one, else from the bases.
      class NucleicBuilder
        include BuilderHelpers

        ALLOWED_PARAMS = %w[direction N C].freeze
        TOKEN_PATTERN = /\A([ACGTU])(?:\(([^()]+)\))?\z/

        def initialize(name_str, params_str, body_str)
          @name = strip_value(name_str)
          @params_str = strip_value(params_str)
          @body_str = strip_value(body_str)
        end

        def build
          params = parse_named_params(@params_str, kind: "nucleic", allowed: ALLOWED_PARAMS)
          direction = params["direction"] || Model::NucleicAcid::DEFAULT_DIRECTION
          unless Model::NucleicAcid::DIRECTIONS.include?(direction)
            raise AsciiChem::ParseError,
                  "nucleic direction #{direction.inspect} is not supported " \
                  "(allowed: #{Model::NucleicAcid::DIRECTIONS.join(', ')})"
          end

          bases = parse_bases(@body_str)
          kind = Model::NucleicAcid.infer_kind(@name, bases.map(&:code))
          validate_bases!(bases, kind)
          Model::NucleicAcid.new(
            name: @name,
            kind: kind,
            direction: direction,
            n_cap: params["N"],
            c_cap: params["C"],
            bases: bases
          )
        end

        private

        def parse_bases(str)
          if str.nil?
            raise AsciiChem::ParseError,
                  "nucleic body is required: give a base sequence"
          end

          bases = str.split("-", -1).each_with_index.map do |raw, index|
            parse_base(raw.strip, index)
          end
          raise AsciiChem::ParseError, "nucleic acid sequence is empty" if bases.empty?

          bases
        end

        def parse_base(token, index)
          if token.empty?
            raise AsciiChem::ParseError,
                  "nucleic acid sequence has an empty base token (position #{index + 1})"
          end

          match = TOKEN_PATTERN.match(token)
          unless match
            raise AsciiChem::ParseError,
                  "invalid nucleic acid base token #{token.inspect} " \
                  "(expected A, C, G, T or U, optionally with a modification such as C(m6A))"
          end

          modification = match[2]&.strip
          modification = nil if modification&.empty?
          Model::NucleicBase.new(code: match[1], modification: modification)
        end

        def validate_bases!(bases, kind)
          bases.each do |base|
            next if Model::NucleicAcid.base_allowed?(kind, base.code)

            allowed = Model::NucleicAcid::BASES[kind].join(", ")
            label = @name ? "nucleic[#{@name}]" : "nucleic"
            if base.code == Model::NucleicAcid::OTHER_BASE[kind]
              raise AsciiChem::ParseError,
                    "#{label} does not accept base #{base.code} " \
                    "(mixed alphabets: #{kind} accepts #{allowed})"
            end
            raise AsciiChem::ParseError,
                  "#{label} has invalid base #{base.code.inspect} (allowed: #{allowed})"
          end
        end
      end

      # Strips the surrounding `"..."` quotes from a quoted text match.
      # Used by both `text_run` and `group_text_run` rules so the
      # model never carries the delimiters — the formatter re-adds them
      # on output.
      module TextNormaliser
        def self.strip_quotes(s)
          s.start_with?('"') && s.end_with?('"') ? s[1..-2] : s
        end
      end
  
      # Applies `@key("value")` molecule annotations to a built
      # Model::Molecule. The annotation type determines which field is
      # set: name → names[], inchi/smiles/cas → identifiers[], etc.
      class AnnotationApplicator
        IDENTIFIER_TYPES = %w[inchi smiles cas iupac cid chebi].freeze
  
        def initialize(molecule, annotations)
          @molecule = molecule
          @annotations = annotations
        end
  
        def apply
          @annotations.each { |ann| apply_one(ann) }
        end
  
        private
  
        def apply_one(ann)
          if ann[:meta_key]
            @molecule.metadata << Model::Molecule::Meta.new(
              name: ann[:meta_key].to_s,
              content: ann[:meta_value].to_s
            )
            return
          end
          type = ann[:ann_type].to_s
          value = ann[:ann_value].to_s
          case type
          when 'name'
            @molecule.names << Model::Name.new(content: value)
          when 'title'
            @molecule.title = value
          when 'formula'
            @molecule.formulas << Model::Molecule::Formula.new(concise: value)
          when 'label'
            @molecule.labels << Model::Molecule::Label.new(value: value)
          when *IDENTIFIER_TYPES
            @molecule.identifiers << Model::Identifier.new(value: value, convention: type)
          else
            @molecule.properties << Model::Molecule::Property.new(title: type, value: value)
          end
        end
      end
  
      # Lifts the inner nodes of a `formula` capture into a flat array.
      class FormulaNormaliser
        def initialize(subtree)
          @subtree = subtree
        end
  
        def to_a
          case @subtree
          when Array then @subtree
          when nil   then []
          else            [@subtree]
          end
        end
      end
  
      # Coefficient is captured as `{ value: "2" }`; we want just the
      # string. nil when no coefficient was present.
      class CoefficientNormaliser
        def initialize(node)
          @node = node
        end
  
        def to_s
          return nil if @node.nil?
  
          v = @node.is_a?(Hash) ? @node[:value] : @node
          v&.to_s
        end
      end
  
      # Multiplicity is captured as `_2` (marker + digits) or nil. Strip
      # the leading underscore.
      class MultiplicityNormaliser
        def initialize(node)
          @node = node
        end
  
        def to_s
          return nil if @node.nil?
  
          s = @node.to_s
          s = s[1..] if s.start_with?('_')
          s
        end
      end
  
      # Builds an Atom, normalising nil/empty strings and pulling apart
      # composite superscripts (charge vs oxidation state vs raw). Exactly
      # one of { charge, oxidation_state, superscript } is set on the
      # resulting atom — they are mutually exclusive views of the
      # superscript position.
      class AtomBuilder
        # Construct from a parse-tree hash. The grammar wraps atoms in
        # `.as(:atom)`, so the transform receives one hash with any of
        # these keys present: `:element`, `:isotope`, `:subscript`,
        # `:superscript`, `:lone_pairs`, `:radical_electrons`,
        # `:ring_closures`. Absent keys default to nil. Lewis markers
        # (`:lone_pairs`, `:radical_electrons`) are captured as
        # colon/dot strings whose length is the count.
        def self.from_parse_tree(attrs)
          hash = attrs.is_a?(Hash) ? attrs : {}
          new(
            hash[:element],
            isotope: hash[:isotope],
            atomic_number: hash[:atomic_number],
            subscript: hash[:subscript],
            superscript: hash[:superscript],
            lone_pairs: lewis_count(hash[:lone_pairs]),
            radical_electrons: lewis_count(hash[:radical_electrons]),
            ring_closures: ring_closures_string(hash[:ring_closures]),
            chirality: hash[:chirality]&.to_s,
            x2: float_or_nil(hash[:x2]),
            y2: float_or_nil(hash[:y2]),
            z2: float_or_nil(hash[:z2]),
            atom_parity: hash[:atom_parity]&.to_s,
            spin_multiplicity: hash[:spin_multiplicity]&.to_s,
            atom_title: hash[:atom_title]&.to_s,
            x_fract: float_or_nil(hash[:x_fract]),
            y_fract: float_or_nil(hash[:y_fract]),
            z_fract: float_or_nil(hash[:z_fract]),
            atom_map: hash[:atom_map]&.to_s
          )
        end
  
        def self.float_or_nil(value)
          return nil if value.nil?
  
          value.to_s.to_f
        end
        private_class_method :float_or_nil
  
        # Convert a Lewis marker (string of `:` or `.`) to its count.
        # nil/empty → nil.
        def self.lewis_count(value)
          return nil if value.nil?
  
          length = value.to_s.length
          length.positive? ? length : nil
        end
        private_class_method :lewis_count
  
        # Normalise the ring-closures capture to a string or nil.
        # parslet delivers the matched digit string or nil if `.maybe`
        # produced nothing.
        def self.ring_closures_string(value)
          s = value.to_s
          s.empty? ? nil : s
        end
        private_class_method :ring_closures_string
  
        def initialize(element, isotope: nil, atomic_number: nil,
                       subscript: nil, superscript: nil,
                       lone_pairs: nil, radical_electrons: nil,
                       ring_closures: nil, chirality: nil,
                       x2: nil, y2: nil, z2: nil, atom_parity: nil,
                       spin_multiplicity: nil, atom_title: nil,
                       x_fract: nil, y_fract: nil, z_fract: nil,
                       atom_map: nil)
          @element = element
          @isotope = isotope
          @atomic_number = atomic_number
          @subscript = subscript
          @superscript = superscript
          @lone_pairs = lone_pairs
          @radical_electrons = radical_electrons
          @ring_closures = ring_closures
          @chirality = chirality
          @x2 = x2
          @y2 = y2
          @z2 = z2
          @atom_parity = atom_parity
          @spin_multiplicity = spin_multiplicity
          @atom_title = atom_title
          @x_fract = x_fract
          @y_fract = y_fract
          @z_fract = z_fract
          @atom_map = atom_map
        end
  
        def build
          charge = detected_charge
          oxidation = detected_oxidation_state
          Model::Atom.new(
            element: @element.to_s,
            isotope: strip_marker(@isotope),
            atomic_number: strip_marker(@atomic_number),
            subscript: strip_marker(@subscript, '_'),
            superscript: raw_superscript(charge, oxidation),
            charge: charge,
            oxidation_state: oxidation,
            lone_pairs: positive_int(@lone_pairs),
            radical_electrons: positive_int(@radical_electrons),
            ring_closures: @ring_closures,
            chirality: @chirality,
            x2: @x2,
            y2: @y2,
            z2: @z2,
            atom_parity: @atom_parity,
            spin_multiplicity: @spin_multiplicity,
            atom_title: @atom_title,
            x_fract: @x_fract,
            y_fract: @y_fract,
            z_fract: @z_fract,
            atom_map: @atom_map
          )
        end
  
        private
  
        def positive_int(value)
          return nil if value.nil?
  
          n = value.to_i
          n.positive? ? n : nil
        end
  
        # Returns the raw superscript only when it isn't a charge or
        # oxidation state (otherwise those carry the info).
        def raw_superscript(charge, oxidation)
          return nil if charge || oxidation
  
          strip_marker(@superscript, '^')
        end
  
        def detected_charge
          s = strip_marker(@superscript, '^')
          return nil unless s
  
          match = s.match(/\A(?<n>\d*)(?<sign>[+-])\z/) ||
                  s.match(/\A(?<sign>[+-])(?<n>\d*)\z/)
          return nil unless match
  
          n = match[:n]
          sign = match[:sign]
          n.empty? ? sign : "#{n}#{sign}"
        end
  
        def detected_oxidation_state
          s = strip_marker(@superscript, '^')
          return nil unless s
  
          match = s.match(/\A\(([IVXLCDM]+)\)\z/)
          match && match[1]
        end
  
        # Strip a leading marker char (`^` or `_`) from the captured
        # value. nil/empty -> nil.
        def strip_marker(value, marker = nil)
          return nil if value.nil?
  
          s = value.to_s
          s = s[1..] if marker && s.start_with?(marker)
          s = s[1..] if s.start_with?('^', '_')
          s.empty? ? nil : s
        end
      end
  
      # Builds a Reaction, mapping the arrow hash into arrow kind and
      # conditions.
      class ReactionBuilder
        ARROW_KINDS = {
          '<=>+' => :donation,
          '<=>-' => :removal,
          '<=>' => :equilibrium,
          '<->' => :resonance,
          '->' => :forward,
          '<-' => :reverse
        }.freeze
  
        def initialize(reactants, arrow, products)
          @reactants = reactants
          @arrow = arrow
          @products = products
        end
  
        def build
          Model::Reaction.new(
            reactants: as_terms(@reactants),
            products: as_terms(@products),
            arrow: kind,
            conditions: conditions
          )
        end
  
        def kind
          ARROW_KINDS.fetch(@arrow[:kind].to_s, :forward)
        end
  
        def conditions
          above = condition_text(@arrow[:above])
          below = condition_text(@arrow[:below])
          return nil unless above || below
  
          Model::Reaction::Conditions.new(above: above, below: below)
        end
  
        def condition_text(node)
          return nil if node.nil?

          text = node.is_a?(Hash) ? node[:text] : node
          text.is_a?(Array) && text.empty? ? nil : text&.to_s # empty bracket (#334)
        end
  
        def as_terms(side)
          case side
          when Array then side
          when nil   then []
          else            [side]
          end
        end
      end
  
      # Builds a ReactionCascade. Parslet delivers the cascade shape in
      # one of two forms depending on how the grammar's sequence
      # flattened:
      #   - Array of segment hashes:
      #     [{ first: <Reaction> }, { arrow:, products: }, ...]
      #   - Single hash with array values:
      #     { first: <Reaction>, arrow: [...], products: [...] }
      # Normalise to a canonical form before building.
      class CascadeBuilder
        def initialize(data)
          @first, @tail = canonicalise(data)
        end
  
        def build
          steps = [@first]
          @tail.each do |arrow, products|
            prev_products = steps.last.products
            steps << ReactionBuilder.new(prev_products, arrow, products).build
          end
          Model::ReactionCascade.new(steps: steps)
        end
  
        private
  
        def canonicalise(data)
          # The grammar wraps the whole leg repeat in one :segments
          # capture (electron-config pattern), which every engine
          # arrays; parslet additionally arrays the first/segments
          # pair. Both reduce to [first, [[arrow, products], ...]].
          hash = data.is_a?(Array) ? data.find { |s| s.is_a?(Hash) && s.key?(:first) } : data
          first = hash[:first]
          [first, wrap(hash[:segments]).map { |seg| [seg[:arrow], seg[:products]] }]
        end

        def wrap(value)


          return [] if value.nil?
  
          value.is_a?(Array) ? value : [value]
        end
      end
  
      # Maps the captured stereo letter to the model's stereo symbol.
      module StereoNormaliser
        def self.normalise(letter)
          Model::Molecule::STEREO_LETTERS.fetch(letter.to_s, :unknown)
        end
      end
  
      # Maps the literal bracket character to the model's bracket symbol.
      module Group
        def self.bracket_kind(char)
          case char
          when '(' then :paren
          when '[' then :square
          when '{' then :brace
          else          :paren
          end
        end
      end

      RULES
    end
  end
end

# frozen_string_literal: true

require 'thor'

module AsciiChem
  # Thor-based command line interface. Invoked via the `asciichem`
  # executable (exe/asciichem).
  class Cli < Thor
    # Use lowercase 'asciichem' as the program name in help output
    # and command banners, matching the executable name.
    package_name 'asciichem'

    desc 'convert -i INPUT -t FORMAT',
         'Convert INPUT to FORMAT (mathml|text|html|latex|svg|structural-svg|model-json|cml|smiles|molfile)'
    method_option :input, aliases: '-i', type: :string,
                          desc: "Source text (or '-' for stdin)"
    method_option :file, aliases: '-f', type: :string,
                         desc: 'Read source from a file'
    method_option :from, type: :string, default: 'asciichem',
                         desc: 'Input grammar: asciichem|smiles|reaction-smiles|smarts|molfile|sdf|xyz|cif|jcamp|mhchem|helm'
    method_option :format, aliases: '-t', type: :string, default: 'mathml',
                           desc: 'Output format'
    def convert
      raise AsciiChem::ParseError, 'provide -i INPUT or -f FILE' unless options['input'] || options['file']

      source = read_source
      records = ingest(source, options[:from])
      records = [records] unless records.is_a?(Array)
      records.each { |formula| puts render(formula, options[:format]) }
    rescue AsciiChem::ParseError => e
      warn "Parse error: #{e.message}"
      exit 1
    rescue AsciiChem::FormatError => e
      warn "Format error: #{e.message}"
      exit 2
    end

    desc 'parse-cml -i INPUT', 'Parse CML XML and emit AsciiChem text'
    method_option :input, aliases: '-i', type: :string, required: true,
                          desc: 'CML XML source'
    def parse_cml
      formula = AsciiChem::Cml.parse(options[:input])
      puts formula.to_text
    rescue AsciiChem::Error => e
      warn "CML parse error: #{e.message}"
      exit 1
    end

    desc 'roundtrip -i INPUT', 'Parse and re-emit; exit non-zero if not equal'
    method_option :input, aliases: '-i', type: :string, required: true
    def roundtrip
      original = options[:input]
      rendered = AsciiChem.parse(original).to_text
      if rendered == original
        puts rendered
        exit 0
      else
        warn "round-trip mismatch:\n  input:    #{original.inspect}\n  rendered: #{rendered.inspect}"
        exit 1
      end
    end

    desc 'lint -i INPUT', 'Run chemistry checks; exit 1 on error, 0 if clean'
    method_option :input, aliases: '-i', type: :string, required: true,
                          desc: 'AsciiChem source text'
    method_option :format, aliases: '-f', type: :string, default: 'text',
                           desc: 'Output format: text or json'
    def lint
      formula = AsciiChem.parse(options[:input])
      diagnostics = AsciiChem::Linter.run(formula)
      output_lint(diagnostics, options[:format])
      exit diagnostics.any? { |d| d.severity == :error } ? 1 : 0
    rescue AsciiChem::ParseError => e
      warn "Parse error: #{e.message}"
      exit 1
    end

    map %w[--version -v] => :version
    desc 'version', 'Print the asciichem version'
    def version
      puts "asciichem #{AsciiChem::VERSION}"
    end

    # Override banner to use lowercase program name consistently.
    def self.banner(command, _namespace = nil, _subcommand = false)
      "asciichem #{command.usage}"
    end

    desc 'resolve --cas X | --name X | ...', 'Resolve a substance from a source (network; cached)'
    method_option :cas, type: :string, desc: 'CAS registry number'
    method_option :name, type: :string, desc: 'Substance name'
    method_option :cid, type: :string, desc: 'PubChem CID'
    method_option :inchikey, type: :string, desc: 'InChIKey'
    method_option :smiles, type: :string, desc: 'SMILES'
    method_option :source, type: :string, default: 'pubchem', desc: 'Resolver source'
    method_option :refresh, type: :boolean, default: false, desc: 'Bypass the cache'
    method_option :format, aliases: '-t', type: :string, default: 'model-json',
                           desc: 'Output: model-json | text | smiles'
    def resolve
      convention, value = %i[cas name cid inchikey smiles]
                          .filter_map { |k| [k, options[k.to_s]] if options[k.to_s] }
                          .first
      raise AsciiChem::Error, 'give one of --cas/--name/--cid/--inchikey/--smiles' unless value

      convention = { cas: 'cas', name: 'name', cid: 'pubchem-cid',
                     inchikey: 'inchikey', smiles: 'smiles' }.fetch(convention)
      substance = AsciiChem::Resolver[options[:source]].new.resolve(
        value: value, convention: convention, refresh: options[:refresh]
      )
      raise AsciiChem::Error, "#{options[:source]} does not know #{value.inspect}" unless substance

      puts case options[:format].to_s
           when 'text' then substance.preferred_name.to_s
           when 'smiles' then substance.identifier_value('canonical-smiles').to_s
           else substance.to_model_json
           end
    rescue AsciiChem::Error => e
      warn "Resolve error: #{e.message}"
      exit 3
    end

    desc 'cite --cas X | --name X | ...', 'Resolve a substance and emit a dataset-type Relaton bibitem (XML)'
    method_option :cas, type: :string, desc: 'CAS registry number'
    method_option :name, type: :string, desc: 'Substance name'
    method_option :cid, type: :string, desc: 'PubChem CID'
    method_option :inchikey, type: :string, desc: 'InChIKey'
    method_option :smiles, type: :string, desc: 'SMILES'
    method_option :source, type: :string, default: 'pubchem', desc: 'Resolver source'
    method_option :format, aliases: '-t', type: :string, default: 'relaton',
                           desc: 'Citation format: relaton|bibtex|csl|ris'
    method_option :refresh, type: :boolean, default: false, desc: 'Bypass the cache'
    def cite
      convention, value = %i[cas name cid inchikey smiles]
                          .filter_map { |k| [k, options[k.to_s]] if options[k.to_s] }
                          .first
      raise AsciiChem::Error, 'give one of --cas/--name/--cid/--inchikey/--smiles' unless value

      convention = { cas: 'cas', name: 'name', cid: 'pubchem-cid',
                     inchikey: 'inchikey', smiles: 'smiles' }.fetch(convention)
      substance = AsciiChem::Resolver[options[:source]].new.resolve(
        value: value, convention: convention, refresh: options[:refresh]
      )
      raise AsciiChem::Error, "#{options[:source]} does not know #{value.inspect}" unless substance

      puts AsciiChem::Citation.write(substance, options[:format])
    rescue AsciiChem::Error => e
      warn "Cite error: #{e.message}"
      exit 4
    end

    desc 'validate -i INPUT', 'Offline identifier validation'
    method_option :input, aliases: '-i', type: :string, required: true
    def validate
      formula = AsciiChem.parse(options[:input])
      annotations = formula.nodes.grep(AsciiChem::Model::Molecule).flat_map(&:identifiers)
      if annotations.empty?
        puts 'no identifier annotations found'
        return
      end
      annotations.each do |identifier|
        known = AsciiChem::Identifiers.known?(identifier.convention)
        valid = known && AsciiChem::Identifiers.valid?(identifier.convention, identifier.value)
        status = if known
                   valid ? 'ok' : 'INVALID'
                 else
                   'unknown convention'
                 end
        puts format('%-12s %-40s %s', identifier.convention, identifier.value, status)
      end
      exit 1 if annotations.any? do |i|
        AsciiChem::Identifiers.known?(i.convention) &&
        !AsciiChem::Identifiers.valid?(i.convention, i.value)
      end
    rescue AsciiChem::ParseError => e
      warn "Parse error: #{e.message}"
      exit 1
    end

    desc 'balance -i INPUT', 'Balance a reaction (smallest positive integer coefficients)'
    method_option :input, aliases: '-i', type: :string,
                          desc: "Reaction source text (or '-' for stdin)"
    method_option :file, aliases: '-f', type: :string, desc: 'Read source from a file'
    method_option :json, type: :boolean, default: false, desc: 'Emit JSON'
    def balance
      formula = AsciiChem::Quantities.balance(quantity_source)
      if options[:json]
        puts json_output(balance_payload(formula))
      else
        puts formula.to_text
      end
    rescue AsciiChem::ParseError, AsciiChem::Quantities::Error => e
      warn "Quantities error: #{e.message}"
      exit 1
    end

    desc 'mass -i INPUT', 'Molar mass and exact (monoisotopic, isotope-aware) mass'
    method_option :input, aliases: '-i', type: :string,
                          desc: "Formula source text (or '-' for stdin)"
    method_option :file, aliases: '-f', type: :string, desc: 'Read source from a file'
    method_option :json, type: :boolean, default: false, desc: 'Emit JSON'
    def mass
      result = AsciiChem::Quantities.mass(quantity_source)
      if options[:json]
        puts json_output(mass_payload(result))
      else
        puts AsciiChem::Quantities::Mass.format(result)
      end
    rescue AsciiChem::ParseError, AsciiChem::Quantities::Error => e
      warn "Quantities error: #{e.message}"
      exit 1
    end

    desc 'oxidation -i INPUT', 'Assign oxidation states from standard rules and charge conservation'
    method_option :input, aliases: '-i', type: :string,
                          desc: "Formula source text (or '-' for stdin)"
    method_option :file, aliases: '-f', type: :string, desc: 'Read source from a file'
    method_option :json, type: :boolean, default: false, desc: 'Emit JSON'
    def oxidation
      result = AsciiChem::Quantities.oxidation(quantity_source)
      if options[:json]
        puts json_output(oxidation_payload(result))
      else
        puts AsciiChem::Quantities::Oxidation.format(result)
      end
    rescue AsciiChem::ParseError, AsciiChem::Quantities::Error => e
      warn "Quantities error: #{e.message}"
      exit 1
    end

    desc 'identity -i INPUT', 'Derive InChI/InChIKey locally from the structure, or a sequence identity for biologics (offline; InChI requires an engine)'
    method_option :input, aliases: '-i', type: :string,
                          desc: "Source text (or '-' for stdin)"
    method_option :file, aliases: '-f', type: :string,
                         desc: 'Read source from a file'
    method_option :from, type: :string, default: 'asciichem',
                         desc: 'Input grammar: asciichem|smiles|molfile'
    method_option :engine_bin, type: :string,
                               desc: 'Path to the inchi-1 binary (overrides the configured engine)'
    method_option :expand, type: :boolean, default: false,
                           desc: 'Expand a polymer, peptide, or nucleic acid to a structure and derive InChI/InChIKey'
    def identity
      formula = ingest(read_source, options[:from])
      biologic = formula.nodes.find { |candidate| AsciiChem::Inchi.not_inchi_able_kind(candidate) }
      unless biologic.nil?
        print_biologic_identity(biologic)
        return
      end

      molecules = molecules_in(formula)
      unless molecules.length == 1
        raise AsciiChem::Error, "identity derivation needs exactly one molecule, got #{molecules.length}"
      end

      engine = identity_engine
      derived = AsciiChem::Inchi.identity_for(molecules.first, engine: engine)
      puts derived.inchi
      puts derived.inchikey if derived.inchikey
    rescue AsciiChem::EngineMissingError, AsciiChem::Error => e
      warn "Identity error: #{e.message}"
      exit 5
    end

    private

    def print_biologic_identity(node)
      derived = AsciiChem::Inchi.identity_for(node, engine: identity_engine, expand: options[:expand])
      puts "sequence-sha256: #{derived.sequence_sha256}"
      puts "helm: #{derived.helm}" if derived.helm
      return unless derived.inchi

      puts derived.inchi
      puts derived.inchikey if derived.inchikey
    end

    def identity_engine
      return AsciiChem::Inchi::BinaryEngine.new(bin: options[:engine_bin]) if options[:engine_bin]

      native_engine
    end

    def read_source
      return File.read(options[:file]) if options[:file]
      return $stdin.read if options[:input] == '-'

      options[:input]
    end

    # The native chemomer engine when one is resolvable (CHEMOMER_LIB or
    # the precompiled chemomer gem) — picked up without flags; nil lets
    # identity_for emit the install guidance.
    def native_engine
      return nil if AsciiChem::Inchi.engine

      AsciiChem::Inchi::NativeEngine.new
    rescue AsciiChem::Error
      nil
    end

    # One ingestion point per input grammar (TODO.v2 09): every
    # grammar funnels into the same semantic model, so every output
    # format works regardless of the input language.
    def ingest(source, from)
      case from.to_s
      when 'asciichem' then AsciiChem.parse(source)
      when 'smiles'
        source.include?('>') ? AsciiChem.parse_reaction_smiles(source) : AsciiChem.parse_smiles(source)
      when 'reaction-smiles', 'reaction_smiles' then AsciiChem.parse_reaction_smiles(source)
      when 'smarts' then AsciiChem.parse_smarts(source)
      when 'molfile' then molfile_formula(source)
      when 'sdf' then AsciiChem.parse_sdf(source)
      when 'xyz' then AsciiChem.parse_xyz(source)
      when 'cif' then AsciiChem::Cif.parse(source)
      when 'jcamp', 'jdx' then AsciiChem::Jcamp.parse(source)
      when 'mhchem' then AsciiChem::Mhchem.parse(source)
      when 'helm' then AsciiChem::Helm.parse(source)
      else
        raise AsciiChem::ParseError, "unknown --from grammar: #{from}"
      end
    end

    # parse_molfile returns a single Molecule; wrap it so every
    # formatter's Formula contract holds.
    def molfile_formula(source)
      text = File.file?(source) ? File.read(source) : source
      AsciiChem::Model::Formula.new(nodes: [AsciiChem.parse_molfile(text)])
    end

    def render(formula, format)
      return formula.to_cml if format.to_sym == :cml
      return formula.to_model_json if format.to_sym == :'model-json'
      return formula.to_smiles if format.to_sym == :smiles
      return AsciiChem::Smiles.write_reaction(formula) if format.to_sym == :'reaction-smiles'
      return AsciiChem::Cif.write(formula) if format.to_sym == :cif
      return formula.nodes.first.to_molfile if format.to_sym == :molfile
      return AsciiChem::Sdf.write(formula).chomp if format.to_sym == :sdf
      return AsciiChem::Xyz.write(formula).chomp if format.to_sym == :xyz
      return AsciiChem::Helm.write(formula) if format.to_sym == :helm

      AsciiChem::Formatter.render(format.to_sym, formula)
    end

    # Molecules anywhere at the top level: direct formula nodes plus
    # reaction terms. Identity derivation needs exactly one molecule.
    def molecules_in(formula)
      formula.nodes.flat_map do |node|
        case node
        when AsciiChem::Model::Reaction then node.reactants + node.products
        when AsciiChem::Model::ReactionCascade
          node.steps.flat_map { |step| step.reactants + step.products }
        else [node]
        end
      end.grep(AsciiChem::Model::Molecule)
    end

    def quantity_source
      unless options['input'] || options['file']
        raise AsciiChem::Quantities::Error, 'provide -i INPUT or -f FILE'
      end

      read_source
    end

    def json_output(payload)
      require 'yeptris/json'
      Yeptris::JSON.dump(payload, pretty: true)
    end

    def balance_payload(formula)
      reaction = formula.nodes.grep(AsciiChem::Model::Reaction).first
      {
        balanced: formula.to_text,
        reactants: side_payload(reaction.reactants),
        products: side_payload(reaction.products)
      }
    end

    def side_payload(molecules)
      molecules.map do |molecule|
        { formula: molecule.to_text.sub(/\A\d+/, ''),
          coefficient: molecule.stoichiometric_coefficient }
      end
    end

    def mass_payload(result)
      {
        formula: result.formula,
        molar_mass: result.molar_mass,
        exact_mass: result.exact_mass,
        composition: result.composition
      }
    end

    def oxidation_payload(result)
      {
        formula: result.formula,
        atoms: result.atoms,
        by_element: result.by_element
      }
    end

    def output_lint(diagnostics, format)
      case format.to_s
      when 'json' then output_lint_json(diagnostics)
      else
        diagnostics.each { |d| puts d }
      end
    end

    def output_lint_json(diagnostics)
      require 'yeptris/json'
      payload = diagnostics.map do |d|
        {
          severity: d.severity.to_s,
          message: d.message,
          node: d.node&.diagnostic_label
        }
      end
      puts Yeptris::JSON.dump(payload, pretty: true)
    end
  end
end

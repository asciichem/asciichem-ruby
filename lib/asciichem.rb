# frozen_string_literal: true

require "parslet"
require "plurimath"

# AsciiChem is an ASCII syntax for representing chemistry.
#
# Top-level entry points:
#   AsciiChem.parse(text)   # => AsciiChem::Model::Formula
#   AsciiChem::Cli.start    # CLI dispatch
module AsciiChem
  autoload :BiologicExpansion, "asciichem/biologic_expansion"
  autoload :Cli, "asciichem/cli"
  autoload :Citation, "asciichem/citation"
  autoload :Cml, "asciichem/cml"
  autoload :ChemomerLib, "asciichem/chemomer_lib"
  autoload :Cif, "asciichem/cif"
  autoload :Context, "asciichem/context"
  autoload :Error, "asciichem/errors"
  autoload :ParseError, "asciichem/errors"
  autoload :LimitError, "asciichem/errors"
  autoload :FormatError, "asciichem/errors"
  autoload :EngineMissingError, "asciichem/errors"
  autoload :Limits, "asciichem/limits"
  autoload :Engine, "asciichem/engine"
  autoload :Formatter, "asciichem/formatter"
  autoload :Global, "asciichem/global"
  autoload :Greek, "asciichem/greek"
  autoload :Helm, "asciichem/helm"
  autoload :Identifiers, "asciichem/identifiers"
  autoload :Inchi, "asciichem/inchi"
  autoload :Jcamp, "asciichem/jcamp"
  autoload :Layout, "asciichem/layout"
  autoload :Linter, "asciichem/linter"
  autoload :Model, "asciichem/model"
  autoload :ModelAdapter, "asciichem/model_adapter"
  autoload :Molfile, "asciichem/molfile"
  autoload :Parser, "asciichem/parser"
  autoload :MechanismGraph, 'asciichem/mechanism_graph'
  autoload :Mhchem, "asciichem/mhchem"
  autoload :Perception, 'asciichem/perception'
  autoload :Quantities, "asciichem/quantities"
  autoload :ReactionRoles, 'asciichem/reaction_roles'
  autoload :PeriodicTable, "asciichem/periodic_table"
  autoload :Resolver, "asciichem/resolver"
  autoload :RingBonds, "asciichem/ring_bonds"
  autoload :Rinchi, "asciichem/rinchi"
  autoload :Rxn, "asciichem/rxn"
  autoload :Sdf, "asciichem/sdf"
  autoload :Smiles, "asciichem/smiles"
  autoload :Structure, "asciichem/structure"
  autoload :TransformRules, "asciichem/transform_rules"
  autoload :VERSION, "asciichem/version"
  autoload :Wire, "asciichem/wire"
  autoload :WireAdapter, "asciichem/wire_adapter"
  autoload :XmlBuilder, "asciichem/xml_builder"
  autoload :Xyz, "asciichem/xyz"

  def self.parse(text)
    Parser.new(text).parse
  end

  # Rebuilds the semantic model from the canonical JSON wire form
  # (asciichem-model v1) — the interchange format every
  # implementation emits.
  def self.from_model_json(json)
    WireAdapter.from_model_json(json)
  end

  # Ingests a SMILES string into the semantic model (TODO.v2 09):
  # one Model::Molecule per dot-disconnected component, explicit
  # bonds and ring closures, renderable by every formatter.
  def self.parse_smiles(smiles)
    Smiles.parse(smiles)
  end

  # Ingests a reaction SMILES (`reactants>agents>products`) into a
  # forward Model::Reaction.
  def self.parse_reaction_smiles(source)
    Smiles.parse_reaction(source)
  end

  # Ingests the SMILES-compatible SMARTS subset; SMARTS query
  # features raise ParseError naming the feature.
  def self.parse_smarts(source)
    Smiles.parse_smarts(source)
  end

  # Ingests a multi-record SDF (`$$$$`-delimited molblocks) into an
  # array of Model::Formula, one per record.
  def self.parse_sdf(source)
    Sdf.parse(source)
  end

  # Ingests one or more XYZ coordinate records into an array of
  # Model::Formula; atoms carry x2/y2/z2 coordinates.
  def self.parse_xyz(source)
    Xyz.parse(source)
  end

  # Emits SDF records for a molecule, formula, or array of either.
  def self.write_sdf(input)
    Sdf.write(input)
  end

  # Emits XYZ records for a molecule, formula, or array of either.
  def self.write_xyz(input, comment: nil)
    Xyz.write(input, comment: comment)
  end

  # Emits reaction SMILES for a forward Model::Reaction.
  def self.write_reaction_smiles(node)
    Smiles.write_reaction(node)
  end

  # Ingests a molfile (CTfile V2000) into a Model::Molecule,
  # preserving atom coordinates.
  def self.parse_molfile(text)
    Molfile.parse(text)
  end

  # Ingests CIF (IUCr Crystallographic Information File) into the
  # semantic model: one Model::Crystal per data block.
  def self.parse_cif(source)
    Cif.parse(source)
  end

  # Ingests JCAMP-DX into the semantic model: one Model::Spectrum.
  def self.parse_jcamp(source)
    Jcamp.parse(source)
  end

  # Ingests mhchem (LaTeX \ce{...} / \pu{...}) into the semantic model.
  def self.parse_mhchem(source)
    Mhchem.parse(source)
  end

  # Ingests a HELM string (the supported peptide/nucleic-acid subset)
  # into the semantic model: one Model::Peptide or Model::NucleicAcid.
  def self.parse_helm(source)
    Helm.parse(source)
  end

  # Prepares worker Ractors; call once on the main Ractor before
  # spawning. Two things keep a worker from raising on first use:
  #
  # - The global content that publishes on first use is published here:
  #   the PARG grammar handle (one parse), the CML schema registration,
  #   the linter and wire registries, the chemomer FFI bindings when an
  #   engine resolves.
  # - Every lazily loaded constant a worker may touch is resolved, since
  #   Ruby 3.3 forbids autoload inside a non-main Ractor: the gem's own
  #   autoload tree and lutaml's lazy serialization/XML autoloads
  #   (lutaml#1866). The loaders run first — they register those
  #   constants — then the tree is resolved.
  #
  # No network is touched. +embedded_math: false+ skips the embedded-math
  # render path — its first use loads the Plurimath typed models, the
  # slowest part of the warm — for processes that never render embedded
  # math in a worker. Returns self.
  def self.warm_for_ractors!(embedded_math: true)
    return self unless Ractor.current == Ractor.main

    warm = parse("H_2O")
    %i[to_text to_mathml to_html to_latex to_svg to_model_json to_cml].each do |format|
      warm.public_send(format)
    end
    from_model_json(warm.to_model_json)
    Yeptris::JSON.dump(Yeptris::JSON.load(warm.to_model_json))
    Cml.parse(warm.to_cml)
    parse("`x^2`").to_mathml if embedded_math
    Linter.run(warm)
    parse_smiles("CCO").to_smiles
    parse_molfile(Molfile.write(parse_smiles("CCO").nodes.first))
    Layout.layout(parse_smiles("CCO").nodes.first, algorithm: "depiction")
    warm_native_engines

    resolve_autoloads(AsciiChem, namespace: "AsciiChem", depth: nil)
    resolve_autoloads(Yeptris, namespace: "Yeptris", depth: nil)
    resolve_autoloads(Lutaml::Model, depth: 2)
    resolve_autoloads(Lutaml::Xml, depth: 2)
    self
  end

  # Deep-resolves a module's autoload entries. +namespace+ bounds the
  # recursion to modules named under it; +depth+ bounds it by nesting
  # (0 = this module only, nil = unbounded). A dangling autoload — a
  # registered constant with no file behind it — is skipped.
  def self.resolve_autoloads(mod, namespace: nil, depth: 0)
    mod.constants(false).each do |name|
      const = begin
        mod.const_get(name)
      rescue NameError, LoadError
        next
      end
      next unless const.is_a?(Module)
      next if namespace && !const.name.to_s.start_with?(namespace)
      next unless depth.nil? || depth.positive?

      resolve_autoloads(const, namespace: namespace, depth: depth && (depth - 1))
    end
    nil
  end

  # The chemomer FFI binding modules publish on the first engine call;
  # without a resolvable engine there is nothing to publish (a worker
  # then gets the usual install instruction).
  def self.warm_native_engines
    lib = ChemomerLib.resolve
    return unless lib

    Inchi::NativeEngine.new(lib: lib).identity(parse("O").nodes.first)
    Rinchi.identity_for(parse("H-O-H -> H-O-H").nodes.first,
                        engine: Rinchi::NativeEngine.new(lib: lib))
    nil
  rescue AsciiChem::Error
    nil
  end
  private_class_method :resolve_autoloads, :warm_native_engines
end

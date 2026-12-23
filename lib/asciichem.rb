# frozen_string_literal: true

require "parslet"
require "plurimath"

# AsciiChem is an ASCII syntax for representing chemistry.
#
# Top-level entry points:
#   AsciiChem.parse(text)   # => AsciiChem::Model::Formula
#   AsciiChem::Cli.start    # CLI dispatch
module AsciiChem
  autoload :Cli, "asciichem/cli"
  autoload :Citation, "asciichem/citation"
  autoload :Cml, "asciichem/cml"
  autoload :ChemomerLib, "asciichem/chemomer_lib"
  autoload :Context, "asciichem/context"
  autoload :Error, "asciichem/errors"
  autoload :ParseError, "asciichem/errors"
  autoload :FormatError, "asciichem/errors"
  autoload :EngineMissingError, "asciichem/errors"
  autoload :Engine, "asciichem/engine"
  autoload :Formatter, "asciichem/formatter"
  autoload :Grammar, "asciichem/grammar"
  autoload :GrammarRules, "asciichem/grammar_rules"
  autoload :Global, "asciichem/global"
  autoload :Greek, "asciichem/greek"
  autoload :Identifiers, "asciichem/identifiers"
  autoload :Inchi, "asciichem/inchi"
  autoload :Layout, "asciichem/layout"
  autoload :Linter, "asciichem/linter"
  autoload :Model, "asciichem/model"
  autoload :ModelAdapter, "asciichem/model_adapter"
  autoload :Molfile, "asciichem/molfile"
  autoload :Parser, "asciichem/parser"
  autoload :MechanismGraph,    'asciichem/mechanism_graph'
  autoload :Perception,        'asciichem/perception'
  autoload :ReactionRoles,     'asciichem/reaction_roles'
  autoload :PeriodicTable, "asciichem/periodic_table"
  autoload :Resolver, "asciichem/resolver"
  autoload :RingBonds, "asciichem/ring_bonds"
  autoload :Rinchi, "asciichem/rinchi"
  autoload :Rxn, "asciichem/rxn"
  autoload :Smiles, "asciichem/smiles"
  autoload :Structure, "asciichem/structure"
  autoload :TransformRules, "asciichem/transform_rules"
  autoload :VERSION, "asciichem/version"
  autoload :Wire, "asciichem/wire"
  autoload :WireAdapter, "asciichem/wire_adapter"
  autoload :XmlBuilder, "asciichem/xml_builder"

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

  # Ingests a molfile (CTfile V2000) into a Model::Molecule,
  # preserving atom coordinates.
  def self.parse_molfile(text)
    Molfile.parse(text)
  end
end

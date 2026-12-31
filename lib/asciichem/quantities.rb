# frozen_string_literal: true

module AsciiChem
  # Quantitative tools on the semantic model (asciichem-ruby#352):
  #
  #   AsciiChem::Quantities.balance("C_3H_8 + O_2 -> CO_2 + H_2O")  # balanced Formula
  #   AsciiChem::Quantities.mass("H_2O")                            # MassResult
  #   AsciiChem::Quantities.oxidation("H_2SO_4")                    # OxidationResult
  #
  # Every entry point accepts AsciiChem source text or a parsed
  # Model::Formula. Failures raise Quantities::Error (an AsciiChem::Error).
  module Quantities
    autoload :Balancer, "asciichem/quantities/balancer"
    autoload :Composition, "asciichem/quantities/composition"
    autoload :Mass, "asciichem/quantities/mass"
    autoload :Oxidation, "asciichem/quantities/oxidation"

    class Error < AsciiChem::Error; end

    MassResult = Struct.new(:formula, :molar_mass, :exact_mass, :composition, keyword_init: true)

    OxidationResult = Struct.new(:formula, :atoms, :by_element, keyword_init: true)

    module_function

    # Solves the smallest positive integer stoichiometric coefficients
    # over element and charge conservation; returns the balanced Formula.
    def balance(input)
      Balancer.balance(input)
    end

    # Molar mass (standard atomic weights) and exact mass (isotope-aware
    # monoisotopic) with the element composition in Hill order.
    def mass(input)
      Mass.mass(input)
    end

    # Oxidation states per atom (authored order) and per element.
    def oxidation(input)
      Oxidation.oxidation(input)
    end
  end
end

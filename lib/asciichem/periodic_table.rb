# frozen_string_literal: true

module AsciiChem
  # Periodic table as a single source of truth for element data.
  # Used by linter checks (element validation, isotope sanity, valence)
  # and any future code that needs chemically-grounded defaults.
  #
  # Adding a new field (e.g. covalent radius for layout, common
  # oxidation states for redox checks) means adding one column to
  # `Element` and populating it across `ELEMENTS` — no other code
  # changes.
  module PeriodicTable
    Element = Struct.new(:symbol, :atomic_number, :max_valence,
                         :atomic_mass, keyword_init: true)

    # IUPAC 2021 standard atomic weights (isotope-averaged) for the
    # most common elements. nil for elements where data isn't yet
    # populated — callers should treat nil as "unknown".
    ATOMIC_MASSES = {
      "H" => 1.008, "He" => 4.0026,
      "Li" => 6.94, "Be" => 9.0122, "B" => 10.81, "C" => 12.011,
      "N" => 14.007, "O" => 15.999, "F" => 18.998, "Ne" => 20.180,
      "Na" => 22.990, "Mg" => 24.305, "Al" => 26.982, "Si" => 28.085,
      "P" => 30.974, "S" => 32.06, "Cl" => 35.45, "Ar" => 39.948,
      "K" => 39.098, "Ca" => 40.078, "Sc" => 44.956, "Ti" => 47.867,
      "V" => 50.942, "Cr" => 51.996, "Mn" => 54.938, "Fe" => 55.845,
      "Co" => 58.933, "Ni" => 58.693, "Cu" => 63.546, "Zn" => 65.38,
      "Ga" => 69.723, "Ge" => 72.630, "As" => 74.922, "Se" => 78.971,
      "Br" => 79.904, "Kr" => 83.798,
      "Rb" => 85.468, "Sr" => 87.62, "Ag" => 107.87, "Cd" => 112.41,
      "Sn" => 118.71, "I" => 126.90, "Xe" => 131.29,
      "Cs" => 132.91, "Ba" => 137.33, "Au" => 196.97, "Hg" => 200.59,
      "Pb" => 207.2, "Bi" => 208.98, "U" => 238.03
    }.freeze

    # Monoisotopic (most abundant natural isotope) masses in Da —
    # exact-mass calculations for unlabelled elements (asciichem-ruby#352).
    # NIST/CIAAW nuclide masses, 6-8 significant decimals.
    MONOISOTOPIC_MASSES = {
      "H" => 1.00782503223, "He" => 4.00260325413,
      "Li" => 7.0160034366, "Be" => 9.012183065, "B" => 11.00930536,
      "C" => 12.0, "N" => 14.00307400443, "O" => 15.99491461957,
      "F" => 18.99840316273, "Ne" => 19.9924401762,
      "Na" => 22.9897692820, "Mg" => 23.985041697, "Al" => 26.98153853,
      "Si" => 27.97692653465, "P" => 30.97376199842, "S" => 31.9720711744,
      "Cl" => 34.968852682, "Ar" => 39.9623831237,
      "K" => 38.9637064864, "Ca" => 39.962590863, "Sc" => 44.95590828,
      "Ti" => 47.94794198, "V" => 50.94395704, "Cr" => 51.94050623,
      "Mn" => 54.93804391, "Fe" => 55.93493633, "Co" => 58.93319429,
      "Ni" => 57.93534241, "Cu" => 62.92959772, "Zn" => 63.92914201,
      "Ga" => 68.9255735, "Ge" => 73.92117776, "As" => 74.92159457,
      "Se" => 79.9165218, "Br" => 78.9183376, "Kr" => 83.9114977282,
      "Rb" => 84.9117897379, "Sr" => 87.9056125, "Ag" => 106.9050916,
      "Cd" => 113.90336509, "Sn" => 119.90220163, "I" => 126.9044719,
      "Xe" => 131.9041550856, "Cs" => 132.9054519610, "Ba" => 137.90524700,
      "Au" => 196.96656879, "Hg" => 201.97064340, "Pb" => 207.9766525,
      "Bi" => 208.9803987, "U" => 238.05078826
    }.freeze

    # Exact nuclide masses (Da) for common isotopes, keyed by element
    # symbol then mass number string — isotope-aware exact mass (`^14C`).
    # An isotope outside this table falls back to its nominal mass
    # number (documented approximation).
    NUCLIDE_MASSES = {
      "H" => { "1" => 1.00782503223, "2" => 2.01410177812, "3" => 3.01604928199 },
      "He" => { "3" => 3.01602932265, "4" => 4.00260325413 },
      "Li" => { "6" => 6.0151228874, "7" => 7.0160034366 },
      "B" => { "10" => 10.01293695, "11" => 11.00930536 },
      "C" => { "12" => 12.0, "13" => 13.00335483507, "14" => 14.0032419884 },
      "N" => { "14" => 14.00307400443, "15" => 15.00010889888 },
      "O" => { "16" => 15.99491461957, "17" => 16.99913175650, "18" => 17.99915961286 },
      "F" => { "19" => 18.99840316273 },
      "Na" => { "23" => 22.9897692820 },
      "Mg" => { "24" => 23.985041697, "25" => 24.985836976, "26" => 25.982592968 },
      "Al" => { "27" => 26.98153853 },
      "Si" => { "28" => 27.97692653465, "29" => 28.97649466490, "30" => 29.973770136 },
      "P" => { "31" => 30.97376199842 },
      "S" => { "32" => 31.9720711744, "33" => 32.9714589098, "34" => 33.967867004,
               "36" => 35.96708071 },
      "Cl" => { "35" => 34.968852682, "37" => 36.965902602 },
      "K" => { "39" => 38.9637064864, "40" => 39.963998166, "41" => 40.9618252579 },
      "Ca" => { "40" => 39.962590863, "42" => 41.95861783, "43" => 42.95876644,
                "44" => 43.95548156, "46" => 45.9536890, "48" => 47.95252276 },
      "Fe" => { "54" => 53.93960899, "56" => 55.93493633, "57" => 56.93539284,
                "58" => 57.93327443 },
      "Cu" => { "63" => 62.92959772, "65" => 64.92778970 },
      "Zn" => { "64" => 63.92914201, "66" => 65.92603381, "67" => 66.92712775,
                "68" => 67.92484455 },
      "Br" => { "79" => 78.9183376, "81" => 80.9162897 },
      "Ag" => { "107" => 106.9050916, "109" => 108.9047553 },
      "I" => { "127" => 126.9044719 },
      "Pb" => { "206" => 205.9744653, "207" => 206.9758969, "208" => 207.9766525 },
      "U" => { "235" => 235.0439299, "238" => 238.05078826 }
    }.freeze

    class << self
      # Look up atomic mass by element symbol. Returns nil for
      # unknown elements or unpopulated entries.
      def atomic_mass(symbol)
        ATOMIC_MASSES[symbol.to_s]
      end

      # The monoisotopic (most abundant natural isotope) mass in Da;
      # nil for elements without data.
      def monoisotopic_mass(symbol)
        MONOISOTOPIC_MASSES[symbol.to_s]
      end

      # The exact mass of a specific nuclide (`"14"`, `"C"`), or nil
      # when the isotope is not in the table.
      def nuclide_mass(symbol, mass_number)
        NUCLIDE_MASSES.dig(symbol.to_s, mass_number.to_s)
      end
    end

    # Subset covering the elements chemistry most commonly deals with.
    # Each entry: symbol => Element. Adding more elements is one
    # line per element; the linter picks them up automatically.
    ELEMENTS = Global.freeze({
      # Period 1
      "H"  => Element.new(symbol: "H",  atomic_number: 1,  max_valence: 1),
      "He" => Element.new(symbol: "He", atomic_number: 2,  max_valence: 0),
      # Period 2
      "Li" => Element.new(symbol: "Li", atomic_number: 3,  max_valence: 1),
      "Be" => Element.new(symbol: "Be", atomic_number: 4,  max_valence: 2),
      "B"  => Element.new(symbol: "B",  atomic_number: 5,  max_valence: 3),
      "C"  => Element.new(symbol: "C",  atomic_number: 6,  max_valence: 4),
      "N"  => Element.new(symbol: "N",  atomic_number: 7,  max_valence: 3),
      "O"  => Element.new(symbol: "O",  atomic_number: 8,  max_valence: 2),
      "F"  => Element.new(symbol: "F",  atomic_number: 9,  max_valence: 1),
      "Ne" => Element.new(symbol: "Ne", atomic_number: 10, max_valence: 0),
      # Period 3
      "Na" => Element.new(symbol: "Na", atomic_number: 11, max_valence: 1),
      "Mg" => Element.new(symbol: "Mg", atomic_number: 12, max_valence: 2),
      "Al" => Element.new(symbol: "Al", atomic_number: 13, max_valence: 3),
      "Si" => Element.new(symbol: "Si", atomic_number: 14, max_valence: 4),
      "P"  => Element.new(symbol: "P",  atomic_number: 15, max_valence: 5),
      "S"  => Element.new(symbol: "S",  atomic_number: 16, max_valence: 6),
      "Cl" => Element.new(symbol: "Cl", atomic_number: 17, max_valence: 1),
      "Ar" => Element.new(symbol: "Ar", atomic_number: 18, max_valence: 0),
      # Period 4 (common)
      "K"  => Element.new(symbol: "K",  atomic_number: 19, max_valence: 1),
      "Ca" => Element.new(symbol: "Ca", atomic_number: 20, max_valence: 2),
      "Sc" => Element.new(symbol: "Sc", atomic_number: 21, max_valence: 3),
      "Ti" => Element.new(symbol: "Ti", atomic_number: 22, max_valence: 4),
      "V"  => Element.new(symbol: "V",  atomic_number: 23, max_valence: 5),
      "Cr" => Element.new(symbol: "Cr", atomic_number: 24, max_valence: 6),
      "Mn" => Element.new(symbol: "Mn", atomic_number: 25, max_valence: 7),
      "Fe" => Element.new(symbol: "Fe", atomic_number: 26, max_valence: 6),
      "Co" => Element.new(symbol: "Co", atomic_number: 27, max_valence: 4),
      "Ni" => Element.new(symbol: "Ni", atomic_number: 28, max_valence: 4),
      "Cu" => Element.new(symbol: "Cu", atomic_number: 29, max_valence: 4),
      "Zn" => Element.new(symbol: "Zn", atomic_number: 30, max_valence: 2),
      "Ga" => Element.new(symbol: "Ga", atomic_number: 31, max_valence: 3),
      "Ge" => Element.new(symbol: "Ge", atomic_number: 32, max_valence: 4),
      "As" => Element.new(symbol: "As", atomic_number: 33, max_valence: 3),
      "Se" => Element.new(symbol: "Se", atomic_number: 34, max_valence: 2),
      "Br" => Element.new(symbol: "Br", atomic_number: 35, max_valence: 1),
      "Kr" => Element.new(symbol: "Kr", atomic_number: 36, max_valence: 0),
      # Period 5 (common)
      "Rb" => Element.new(symbol: "Rb", atomic_number: 37, max_valence: 1),
      "Sr" => Element.new(symbol: "Sr", atomic_number: 38, max_valence: 2),
      "Y"  => Element.new(symbol: "Y",  atomic_number: 39, max_valence: 3),
      "Zr" => Element.new(symbol: "Zr", atomic_number: 40, max_valence: 4),
      "Nb" => Element.new(symbol: "Nb", atomic_number: 41, max_valence: 5),
      "Mo" => Element.new(symbol: "Mo", atomic_number: 42, max_valence: 6),
      "Tc" => Element.new(symbol: "Tc", atomic_number: 43, max_valence: 6),
      "Ru" => Element.new(symbol: "Ru", atomic_number: 44, max_valence: 6),
      "Rh" => Element.new(symbol: "Rh", atomic_number: 45, max_valence: 6),
      "Pd" => Element.new(symbol: "Pd", atomic_number: 46, max_valence: 4),
      "Ag" => Element.new(symbol: "Ag", atomic_number: 47, max_valence: 4),
      "Cd" => Element.new(symbol: "Cd", atomic_number: 48, max_valence: 2),
      "In" => Element.new(symbol: "In", atomic_number: 49, max_valence: 3),
      "Sn" => Element.new(symbol: "Sn", atomic_number: 50, max_valence: 4),
      "Sb" => Element.new(symbol: "Sb", atomic_number: 51, max_valence: 3),
      "Te" => Element.new(symbol: "Te", atomic_number: 52, max_valence: 2),
      "I"  => Element.new(symbol: "I",  atomic_number: 53, max_valence: 1),
      "Xe" => Element.new(symbol: "Xe", atomic_number: 54, max_valence: 0),
      # Period 6 (common)
      "Cs" => Element.new(symbol: "Cs", atomic_number: 55, max_valence: 1),
      "Ba" => Element.new(symbol: "Ba", atomic_number: 56, max_valence: 2),
      "W"  => Element.new(symbol: "W",  atomic_number: 74, max_valence: 6),
      "Pt" => Element.new(symbol: "Pt", atomic_number: 78, max_valence: 4),
      "Au" => Element.new(symbol: "Au", atomic_number: 79, max_valence: 6),
      "Hg" => Element.new(symbol: "Hg", atomic_number: 80, max_valence: 2),
      "Tl" => Element.new(symbol: "Tl", atomic_number: 81, max_valence: 3),
      "Pb" => Element.new(symbol: "Pb", atomic_number: 82, max_valence: 4),
      "Bi" => Element.new(symbol: "Bi", atomic_number: 83, max_valence: 3),
      # Period 7 (common)
      "U"  => Element.new(symbol: "U",  atomic_number: 92, max_valence: 6)
    })

    def self.element(symbol)
      ELEMENTS[symbol.to_s]
    end

    def self.known?(symbol)
      ELEMENTS.key?(symbol.to_s)
    end

    def self.atomic_number(symbol)
      element(symbol.to_s)&.atomic_number
    end

    def self.max_valence(symbol)
      element(symbol.to_s)&.max_valence
    end

    def self.symbols
      ELEMENTS.keys
    end
  end
end

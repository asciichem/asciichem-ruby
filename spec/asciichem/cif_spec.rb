# frozen_string_literal: true

require "spec_helper"
require "stringio"
require "asciichem/cli"

RSpec.describe AsciiChem::Cif do
  let(:nacl_cif) do
    <<~CIF
      # sodium chloride (rock salt)
      data_NaCl
      _cell_length_a 5.640(2)
      _cell_length_b 5.640(2)
      _cell_length_c 5.640(2)
      _cell_angle_alpha 90
      _cell_angle_beta 90
      _cell_angle_gamma 90
      _symmetry_space_group_name_H-M 'F m -3 m'
      loop_
      _atom_site_label
      _atom_site_type_symbol
      _atom_site_fract_x
      _atom_site_fract_y
      _atom_site_fract_z
      Na1 Na 0.0000 0.0000 0.0000
      Cl1 Cl 0.5000 0.5000 0.5000
    CIF
  end

  describe ".parse" do
    it "imports a NaCl CIF to crystal text" do
      expect(described_class.parse(nacl_cif).to_text).to eq(
        'crystal[NaCl](a=5.64,b=5.64,c=5.64,alpha=90,beta=90,gamma=90,' \
        'sg=F m -3 m){Na@t("Na1")@f(0,0,0) Cl@t("Cl1")@f(0.5,0.5,0.5)}'
      )
    end

    it "reads a COD-style CIF with extra tags and skipped loops" do
      cif = <<~CIF
        data_Al2O3
        _audit_creation_method 'from COD 1011012'
        _cell_length_a 4.759
        _cell_length_b 4.759
        _cell_length_c 12.993
        _cell_angle_alpha 90
        _cell_angle_beta 90
        _cell_angle_gamma 120
        _space_group_name_H-M_alt 'R -3 c H'
        _space_group_IT_number 167
        _publ_section_title
        ;
        Corundum
        #
        ;
        loop_
        _symmetry_equiv_pos_as_xyz
        'x, y, z'
        '-y, x-y, z'
        loop_
        _atom_site_label
        _atom_site_type_symbol
        _atom_site_fract_x
        _atom_site_fract_y
        _atom_site_fract_z
        _atom_site_occupancy
        _atom_site_U_iso_or_equiv
        Al1 Al 0.00000 0.00000 0.35216 1.0 0.0052
        O1 O 0.30624 0.00000 0.25000 1.0 0.0061
      CIF
      formula = described_class.parse(cif)
      crystal = formula.nodes.first
      expect(crystal.name).to eq("Al2O3")
      expect(crystal.a).to eq("4.759")
      expect(crystal.gamma).to eq("120")
      expect(crystal.spacegroup).to eq("R -3 c H")
      expect(crystal.atoms.map(&:element)).to eq(%w[Al O])
      expect(crystal.atoms.first.x_fract).to eq(0.0)
      expect(crystal.atoms.first.z_fract).to eq(0.35216)
      expect(crystal.atoms.first.atom_title).to eq("Al1")
      expect(formula.to_text).to include("crystal[Al2O3](a=4.759,b=4.759,c=12.993,")
    end

    it "falls back to the IT number when no H-M name is present" do
      cif = <<~CIF
        data_x
        _cell_length_a 4
        _space_group_IT_number 225
        loop_
        _atom_site_label
        _atom_site_fract_x
        _atom_site_fract_y
        _atom_site_fract_z
        Cu1 0 0 0
      CIF
      crystal = described_class.parse(cif).nodes.first
      expect(crystal.spacegroup).to eq("225")
      expect(crystal.atoms.first.element).to eq("Cu")
      expect(crystal.atoms.first.atom_title).to eq("Cu1")
    end

    it "derives the element from the label when type_symbol is absent" do
      cif = <<~CIF
        data_x
        _cell_length_a 5
        loop_
        _atom_site_label
        _atom_site_fract_x
        _atom_site_fract_y
        _atom_site_fract_z
        OW1 0.25 0.25 0.25
      CIF
      crystal = described_class.parse(cif).nodes.first
      expect(crystal.atoms.first.element).to eq("O")
    end

    it "imports multiple data blocks as multiple crystal nodes" do
      cif = <<~CIF
        data_A
        _cell_length_a 3
        data_B
        _cell_length_a 4
      CIF
      formula = described_class.parse(cif)
      expect(formula.nodes.map(&:name)).to eq(%w[A B])
      expect(formula.nodes.map(&:a)).to eq(%w[3 4])
    end

    it "accepts an empty atom site loop and just the cell" do
      cif = "data_empty\n_cell_length_a 5\nloop_\n_atom_site_label\n_atom_site_fract_x\n_atom_site_fract_y\n_atom_site_fract_z\n"
      crystal = described_class.parse(cif).nodes.first
      expect(crystal.atoms).to eq([])
      expect(crystal.a).to eq("5")
    end

    it "rejects input without a data_ block" do
      expect { described_class.parse("_cell_length_a 5\n") }
        .to raise_error(AsciiChem::ParseError, /outside a data_ block/)
      expect { described_class.parse("") }
        .to raise_error(AsciiChem::ParseError, /no data_ block/)
    end

    it "rejects an atom site loop without fractional coordinates" do
      cif = <<~CIF
        data_x
        _cell_length_a 5
        loop_
        _atom_site_label
        _atom_site_type_symbol
        _atom_site_Cartn_x
        _atom_site_Cartn_y
        _atom_site_Cartn_z
        Na1 Na 0 0 0
      CIF
      expect { described_class.parse(cif) }
        .to raise_error(AsciiChem::ParseError, /_atom_site_fract_x/)
    end

    it "rejects an invalid number with its line" do
      cif = "data_x\n_cell_length_a 5.6.4\n"
      expect { described_class.parse(cif) }
        .to raise_error(AsciiChem::ParseError, /invalid number "5\.6\.4" \(line 2\)/)
    end

    it "rejects a loop whose values do not fill the rows" do
      cif = <<~CIF
        data_x
        loop_
        _atom_site_label
        _atom_site_fract_x
        _atom_site_fract_y
        _atom_site_fract_z
        Na1 0 0
      CIF
      expect { described_class.parse(cif) }
        .to raise_error(AsciiChem::ParseError, /do not divide 3 values/)
    end

    it "rejects an unterminated quoted value" do
      cif = "data_x\n_cell_length_a '5.64\n"
      expect { described_class.parse(cif) }
        .to raise_error(AsciiChem::ParseError, /unterminated quoted value at line 2/)
    end

    it "rejects an unterminated text field" do
      cif = "data_x\n_publ_section_title\n;\nopen text\n"
      expect { described_class.parse(cif) }
        .to raise_error(AsciiChem::ParseError, /unterminated text field starting at line 3/)
    end

    it "rejects a symbol that cannot yield an element" do
      cif = <<~CIF
        data_x
        _cell_length_a 5
        loop_
        _atom_site_type_symbol
        _atom_site_fract_x
        _atom_site_fract_y
        _atom_site_fract_z
        12 0 0 0
      CIF
      expect { described_class.parse(cif) }
        .to raise_error(AsciiChem::ParseError, /cannot derive an element symbol from "12"/)
    end

    it "rejects save frames clearly" do
      expect { described_class.parse("data_x\nsave_frame1\n") }
        .to raise_error(AsciiChem::ParseError, /unsupported CIF construct "save_frame1"/)
    end
  end

  describe ".write" do
    it "writes minimal deterministic CIF that re-imports to the same model" do
      crystal = AsciiChem.parse("crystal[NaCl](a=5.64,b=5.64,c=5.64,alpha=90,beta=90,gamma=90,sg=Fm-3m){Na@t(\"Na1\")@f(0,0,0) Cl@t(\"Cl1\")@f(0.5,0.5,0.5)}")
      cif = described_class.write(crystal)
      expect(cif).to eq(<<~CIF)
        data_NaCl
        _cell_length_a 5.64
        _cell_length_b 5.64
        _cell_length_c 5.64
        _cell_angle_alpha 90
        _cell_angle_beta 90
        _cell_angle_gamma 90
        _symmetry_space_group_name_H-M Fm-3m
        loop_
        _atom_site_label
        _atom_site_type_symbol
        _atom_site_fract_x
        _atom_site_fract_y
        _atom_site_fract_z
        Na1 Na 0 0 0
        Cl1 Cl 0.5 0.5 0.5
      CIF
      reimported = described_class.parse(cif)
      expect(reimported.to_text).to eq(crystal.to_text)
      expect(reimported.nodes.first).to eq(crystal.nodes.first)
    end

    it "generates labels for atoms without a title and quotes spaced space groups" do
      crystal = AsciiChem.parse("crystal[X](a=3,sg=P 21/c){Na@f(0,0,0) O@f(0.25,0.25,0.25)}")
      cif = described_class.write(crystal)
      expect(cif).to include("_symmetry_space_group_name_H-M 'P 21/c'")
      expect(cif).to include("Na1 Na 0 0 0")
      expect(cif).to include("O2 O 0.25 0.25 0.25")
      reimported = described_class.parse(cif).nodes.first
      expect(reimported.atoms.map(&:atom_title)).to eq(%w[Na1 O2])
      expect(reimported.a).to eq("3")
      expect(reimported.spacegroup).to eq("P 21/c")
      expect(reimported.atoms.map(&:x_fract)).to eq([0.0, 0.25])
    end

    it "writes one block per crystal in a formula" do
      formula = described_class.parse("data_A\n_cell_length_a 3\ndata_B\n_cell_length_a 4\n")
      cif = described_class.write(formula)
      expect(cif).to eq("data_A\n_cell_length_a 3\n\ndata_B\n_cell_length_a 4\n")
    end

    it "rejects a formula without crystals" do
      expect { described_class.write(AsciiChem.parse("H_2O")) }
        .to raise_error(AsciiChem::ParseError, /CIF output needs a crystal/)
    end

    it "rejects atoms without fractional coordinates" do
      crystal = AsciiChem::Model::Crystal.new(
        name: "X", a: "3",
        atoms: [AsciiChem::Model::Atom.new(element: "Na")]
      )
      expect { described_class.write(crystal) }
        .to raise_error(AsciiChem::ParseError, /fractional coordinates on atom Na/)
    end
  end

  describe "CLI" do
    def run(*argv)
      original = $stdout
      $stdout = StringIO.new
      AsciiChem::Cli.start(argv)
      $stdout.string
    rescue SystemExit
      $stdout.string
    ensure
      $stdout = original
    end

    it "converts CIF input to AsciiChem text with --from cif" do
      out = run("convert", "-i", nacl_cif, "--from", "cif", "-t", "text")
      expect(out.strip).to eq(
        'crystal[NaCl](a=5.64,b=5.64,c=5.64,alpha=90,beta=90,gamma=90,' \
        'sg=F m -3 m){Na@t("Na1")@f(0,0,0) Cl@t("Cl1")@f(0.5,0.5,0.5)}'
      )
    end

    it "converts a crystal to CIF with -t cif" do
      out = run("convert", "-i", "crystal[NaCl](a=5.64,sg=Fm-3m){Na@f(0,0,0)}", "-t", "cif")
      expect(out).to include("data_NaCl\n_cell_length_a 5.64\n")
      expect(out).to include("_symmetry_space_group_name_H-M Fm-3m\n")
      expect(out).to include("Na1 Na 0 0 0")
    end

    it "exits 1 with a parse error for malformed CIF" do
      expect { AsciiChem::Cli.start(["convert", "-i", "not a cif", "--from", "cif"]) }
        .to raise_error(SystemExit) { |error| expect(error.status).to eq(1) }
    end
  end
end

# frozen_string_literal: true

require "spec_helper"

RSpec.describe AsciiChem::BiologicExpansion do
  def expand(source)
    node = AsciiChem.parse(source).nodes.first
    described_class.expand(node)
  end

  describe "peptide expansion" do
    it "expands a peptide to a stereochemical molecule" do
      molecule = expand("peptide{Ala-Gly}")
      expect(molecule).to be_a(AsciiChem::Model::Molecule)
      expect(AsciiChem::Smiles.write(molecule)).to eq("N[C@@H](C)C(=O)NCC(=O)O")
    end

    it "flips the alpha centre for D residues" do
      molecule = expand("peptide{D-Ala-Gly}")
      expect(AsciiChem::Smiles.write(molecule)).to eq("N[C@H](C)C(=O)NCC(=O)O")
    end

    it "applies N-acyl, N-terminal cap, and C-terminal amide groups" do
      molecule = expand("peptide(N=Ac,C=NH2){Ala-Gly}")
      expect(AsciiChem::Smiles.write(molecule)).to eq("N(C(=O)C)[C@@H](C)C(=O)NCC(=O)N")
    end

    it "handles Pro and the Sec/Pyl side chains" do
      expect(AsciiChem::BiologicExpansion.atom_count(expand("peptide{Sec-Pyl}"))).to eq(24)
      pro = expand("peptide{Pro-Ala}")
      expect(AsciiChem::Smiles.write(pro)).to eq("N1CCC[C@H]1C(=O)N[C@@H](C)C(=O)O")
    end

    it "rejects unsupported caps and conflicting N-terminal acyl groups" do
      expect { expand("peptide(N=CH3){Ala}") }
        .to raise_error(AsciiChem::Error, /unsupported N-terminal cap/)
      expect { expand("peptide(C=CH3){Ala}") }
        .to raise_error(AsciiChem::Error, /unsupported C-terminal cap/)
      expect { expand("peptide(N=Ac){Ac-Ala}") }
        .to raise_error(AsciiChem::Error, /two N-terminal acyl groups/)
    end

    it "rejects an atom-cap overflow" do
      residues = Array.new(300) { AsciiChem::Model::PeptideResidue.new(code: "Ala") }
      node = AsciiChem::Model::Peptide.new(residues: residues)
      expect { described_class.expand(node) }
        .to raise_error(AsciiChem::Error, /exceed the atom cap/)
    end
  end

  describe "nucleic-acid expansion" do
    it "expands DNA and RNA sequences to phosphodiester molecules" do
      dna = expand("nucleic[DNA]{A-G}")
      expect(dna).to be_a(AsciiChem::Model::Molecule)
      expect(AsciiChem::Smiles.write(dna)).to include("P(O)(=O)")
      rna = expand("nucleic[RNA]{A-U}")
      expect(AsciiChem::Smiles.write(rna)).to include("P(O)(=O)")
    end

    it "rejects modified bases and unsupported caps" do
      expect { expand("nucleic[RNA]{A-U(m)}") }
        .to raise_error(AsciiChem::Error, /modified base/)
      expect { expand("nucleic[DNA](N=H){A-G}") }
        .to raise_error(AsciiChem::Error, /unsupported N-terminal cap/)
    end

    it "rejects an atom-cap overflow before building the chain" do
      bases = Array.new(30) { AsciiChem::Model::NucleicBase.new(code: "A") }
      node = AsciiChem::Model::NucleicAcid.new(kind: "DNA", bases: bases)
      expect { described_class.expand(node) }
        .to raise_error(AsciiChem::Error, /exceed the atom cap/)
    end
  end

  describe "polymer expansion" do
    it "expands a fixed-n single-block polymer between head and tail caps" do
      expect(AsciiChem::Smiles.write(expand("polymer[PE](n=2,head=H,tail=H){CH_2-CH_2}")))
        .to eq("CCCC")
      expect(AsciiChem::Smiles.write(expand("polymer[PVC](n=2){CH_2-CH(Cl)}")))
        .to eq("CC(Cl)CCCl")
      expect(AsciiChem::Smiles.write(expand("polymer[PE](n=2,head=CH_3,tail=OH){CH_2-CH_2}")))
        .to eq("CCCCCO")
    end

    it "rejects unknown n, block polymers, and non-finite degrees" do
      expect { expand("polymer[PE](n=unknown){CH_2-CH_2}") }
        .to raise_error(AsciiChem::Error, /degree of polymerization/)
      expect { expand("polymer[PE](n=0){CH_2-CH_2}") }
        .to raise_error(AsciiChem::Error, /degree of polymerization/)
      block = "polymer[PS-b-PMMA](n=2){block[PS](n=1){CH_2-CH_2} . block[PMMA](n=1){CH_2-CH_2}}"
      expect { expand(block) }
        .to raise_error(AsciiChem::Error, /only a single plain repeat-unit block/)
    end

    it "rejects formula-compressed repeat-unit atoms" do
      expect { expand("polymer[PS](n=2){CH_2-CH(C_6H_5)}") }
        .to raise_error(AsciiChem::Error, /formula-compressed atom C_6/)
    end

    it "rejects annotated repeat-unit atoms such as ring closures" do
      expect { expand("polymer[CP](n=2){C1-C-C1}") }
        .to raise_error(AsciiChem::Error, /annotated atom C/)
    end

    it "rejects an n beyond the atom cap" do
      expect { expand("polymer[PE](n=1000){CH_2-CH_2}") }
        .to raise_error(AsciiChem::Error, /exceeds the atom cap/)
    end

    it "rejects a body whose expanded structure exceeds the atom cap" do
      expect { expand("polymer[PE](n=200){CH_2-CH_2}") }
        .to raise_error(AsciiChem::Error, /atom cap/)
    end
  end
end

# Design note: polymers and biologics (repeat units, peptides, nucleic acids, HELM)

Status: **proposal / design-first** (asciichem-ruby#353). No grammar
artifact change is made by this note; the proposed contract awaits the
maintainer's acceptance before the grammar, model schemas, corpus, and
the four implementations are touched.

## Motivation

AsciiChem models small molecules, reactions, crystals, spectra, and
mechanisms. Polymers and biologics (peptides, oligonucleotides) are
routine in standards documents (ISO/ASTM polymer nomenclature, biological
drug naming) yet have no representation. This note proposes a minimal
syntax and model contract aligned with IUPAC recommendations, keeps the
canonical-text round-trip rule, and defines the identity/InChI posture
explicitly.

## Normative references

- IUPAC, *Compendium of Polymer Terminology and Nomenclature (IUPAC
  Recommendations 2008)*, RSC 2009 (the "Purple Book").
- IUPAC, *Nomenclature of Regular Single-Strand Organic Polymers
  (Recommendations 2001)*, Pure Appl. Chem. **74** (2002) 1921–1956.
- IUPAC–IUB Joint Commission on Biochemical Nomenclature, *Nomenclature
  and Symbolism for Amino Acids and Peptides (Recommendations 1983)*,
  Pure Appl. Chem. **56** (1984) 595–624.
- IUPAC–IUB Commission on Biochemical Nomenclature, *Abbreviations and
  Symbols for Nucleic Acids, Polynucleotides and their Constituents*,
  Pure Appl. Chem. **40** (1974) 309–314 (and later IUPAC nucleotide
  nomenclature recommendations).
- Zhang et al., *HELM: Hierarchical Editing Language for
  Macromolecules*, J. Chem. Inf. Model. **52** (2012) 2956–2962.

## Proposed syntax

The beyond-formulas constructs (`crystal[...](...){...}`,
`spectrum[...](...){...}`, `mechanism{...}`) establish the pattern:
a keyword, an optional bracketed name, optional `(key=value,...)`
parameters, and a `{...}` body. Polymers and biologics follow the same
shape with distinct keywords.

### 1. Polymer repeat units

```text
polymer[PE](n=1000,head=H,tail=H){CH_2-CH_2}
polymer[PEG](n=45,head=CH_3,tail=OH){CH_2-CH_2-O}
polymer[PVC](n=800){CH_2-CH(Cl)}
```

- `polymer[<name>](<params>){<repeat-unit>}` — a single repeat unit.
- The body is a normal AsciiChem molecular fragment with two open
  valences at the ends (a purely inner-connectivity fragment is
  parenthesised when needed, e.g. `{-(CH_2)4-}`).
- Parameters: `n=<integer>` degree of polymerization (required;
  `n=unknown` for an unspecified degree), `head=<fragment>` and
  `tail=<fragment>` end groups (default `H`), optional `dispersity=`,
  `tacticity=` (`isotactic|syndiotactic|atactic`) as free-text metadata.
- Copolymers and block copolymers are sequences of named blocks:

```text
polymer[PS-b-PMMA](n=2){
  block[PS](n=100){CH_2-CH(C_6H_5)} . block[PMMA](n=200){CH_2-C(CH_3)(CO_2CH_3)}
}
```

  `block[<name>](n=<integer>){<repeat-unit>}` blocks are joined by the
  existing adduct ` . ` connective; `ratio=` or `n=` on the outer node
  records the total degree of polymerization. Alternating, statistical,
  and graft copolymers reuse the same block list with a `type=` parameter
  (`alternating|statistical|graft`) that records the connectivity class
  without changing the repeat-unit model.

### 2. Peptides

```text
peptide[glucagon](direction=N->C){His-Ser-Gln-Gly-Thr-Phe-Thr-Ser-Asp-Tyr-Ser-Lys-Tyr-Leu-Asp-Ser-Arg-Arg-Ala-Gln-Asp-Phe-Val-Gln-Trp-Leu-Met-Asn-Thr}
peptide[d-Ala-d-Ala](direction=N->C,N=H,C=OH){D-Ala-D-Ala}
```

- `peptide[<name>](direction=N->C, N=<cap>, C=<cap>){<residue>-<residue>-...}`
  — residues in N→C order separated by `-` (direction `C->N` reverses
  the written order, default `N->C`).
- Canonical residue tokens are the three-letter IUPAC symbols
  (`Ala`, `Gly`, `Ser`, …), avoiding the one-letter/element-symbol
  collisions (`C`, `N`, `O`, `S`, `P`); a one-letter shorthand is
  deferred to a later extension.
- Modifications are parenthesised residue prefixes/suffixes:
  `D-Ala` for the D-configuration, `Ac-Ala` for N-acetylation,
  `Ala-NH2` for the C-amide; cross-links and non-standard residues are
  declared as `residue[X](smiles=...)` blocks after the sequence when
  needed (design placeholder, not part of the first grammar cut).

### 3. Nucleic acids

```text
nucleic[DNA](direction=5->3){A-G-C-T}
nucleic[RNA](direction=5->3,N=OH,C=OH){A-U-G-C}
nucleic[siRNA](direction=5->3){A-U-G-C(m6A)-A}
```

- `nucleic[<name>](direction=5->3, N=<cap>, C=<cap>){<base>-...}` —
  `DNA` accepts `A C G T`, `RNA` accepts `A C G U` (mixed alphabets are
  rejected: `T` in `RNA` and `U` in `DNA` are errors); `direction=3->5`
  reverses the written order (default `5->3`).
- Modifications are parenthesised base prefixes, e.g. `m6A`, `5mC`
  (IUPAC modified-nucleoside abbreviations); canonical text keeps the
  authored modifier.

### 4. HELM

HELM (Hierarchical Editing Language for Macromolecules) is an exchange
notation, not a native AsciiChem syntax. Recommended posture: treat HELM
like SMILES/molfile/mhchem — an **ingest/egress edge** (`--from helm`,
`-t helm`) that maps simple peptide and nucleic-acid HELM to the native
`peptide`/`nucleic` nodes, and rejects unsupported HELM (arbitrary
monomer libraries, connection chemistry outside the native node) with a
positioned error. Native HELM node syntax is not proposed.

## Model and wire contract

- New node kinds in asciichem-model v1 (additive schemas):
  - `polymer` — `name?`, `params` (n, head, tail, tacticity, …),
    `blocks: [{ name?, count, nodes: [Node] }]`.
  - `peptide` — `name?`, `direction` (`"N->C"|"C->N"`), `N?`, `C?`,
    `residues: [{ code, modification? }]`.
  - `nucleic-acid` — `name?`, `kind` (`DNA`|`RNA`), `direction`
    (`"5->3"|"3->5"`), `N?`, `C?`, `bases: [{ code, modification? }]`.
- TS types regenerated from the schemas; corpus fixtures added
  (`polymers.json`, `peptides.json`, `nucleic-acids.json`).
- CML mapping: CML has a native `<polymer>` element (repeat units and
  end groups) — map `polymer` there; peptides/nucleic acids have no CML
  wire, so they ride the existing `aci:` extension channel as
  `<aci:peptide>` / `<aci:nucleic-acid>` elements until chemicalml gains
  a canonical form. Wire round-trip is lossless through the `aci:`
  channel.
- Linter: element/valence checks skip repeat-unit boundaries; a new
  `polymer-count` check validates `n` (positive integer or unknown) and
  peptide/nucleic alphabet checks run on the residue list.

## Identity / InChI posture

- **InChI is defined for small molecules, not polymers.** No InChI layer
  represents an unspecified degree of polymerization. `identity` on a
  `polymer` with `n=unknown`, a range, or a block copolymer rejects with
  a clear `not InChI-able: polymer` message; a fixed small `n` may be
  expanded to a discrete molecule up to a documented atom cap, but this
  is opt-in and never changes the canonical model.
- Peptides and nucleic acids are discrete molecules and can derive
  InChI/InChIKey through the existing engine when the residue list is
  expanded to a structure; sequence-level identity (monomer sequence
  digest, HELM where applicable) is carried as a separate convention
  (`sequence-sha256`, `helm`) rather than a forged InChI.

## Renderers

- Text: canonical round-trip for all three nodes (the grammar captures
  the body verbatim; canonical text normalises whitespace and residue
  separators).
- MathML/HTML/LaTeX: repeat-unit bracket notation `[ … ]_n`, sequence
  typography for peptides/nucleic acids.
- SVG: bracket-and-subscript repeat-unit diagram for polymers; sequence
  letter rows for peptides/nucleic acids.

## Rollout plan

1. Maintainer review of this note and the syntax/parameter names
   (open questions below).
2. Grammar contract change in `asciichem-grammar` (new PARG artifact
   version) + model schemas in `asciichem-model`.
3. Corpus-first implementation across Ruby, TypeScript, Python, and
   Rust; renderers and identity posture as above.
4. This note moves into the site docs under Guides once implemented.

## Open questions for the maintainer

1. Keywords: `polymer` / `peptide` / `nucleic` (proposed) vs a unified
   `biopolymer[kind]` node.
2. Direction tokens: `N->C` / `5->3` (ASCII, proposed) —
   `5'-3'` spelling is friendlier to chemists but adds quoting rules.
3. Three-letter residue codes only in the first cut (proposed), or
   one-letter codes with an explicit `alphabet=1` mode.
4. Whether one-letter-vs-element ambiguity is acceptable when the
   residue list is declared inside `peptide{...}` (the context
   disambiguates: `C` = cysteine, `N` = asparagine).
5. HELM: ingest/egress edge only (proposed) vs a native `helm` node.

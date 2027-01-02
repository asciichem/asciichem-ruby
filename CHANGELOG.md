# Changelog

All notable changes to AsciiChem are documented here.
This project follows [Semantic Versioning](https://semver.org/).

## [1.2.20.28] - 2027-01-02

### Added

- Benchmark harness v2 (benchmark contract v1): the vendored
  `benchmarks/workload.json` shared workload from the asciichem-tests
  contract, a canonical Text correctness gate checked per input before
  timing, and the `asciichem-benchmark/v1` JSON result (per-input
  samples, median/min/max/stdev, suite aggregate, environment
  metadata) written via `BENCH_JSON`; the benchmark workflow verifies
  the vendored workload against the pinned contract and uploads the
  JSON artifact.

## [1.2.20.27] - 2027-01-01

### Fixed

- The SMILES sanity validator strips bracket atoms with a linear
  character scan instead of a regular expression, removing a
  polynomial-ReDoS CodeQL warning on hostile identifier input (#379).

## [1.2.20.26] - 2027-01-01

### Added

- One-letter peptide residue shorthand: `A-G-S` parses to the
  canonical three-letter residues (the 20 standard codes plus `U` for
  Sec and `O` for Pyl); `D`/`L` resolve as Asp/Leu unless they precede
  a three-letter residue or another modifier (`D-Ala` is D-Ala,
  `D-A-G` is Asp-Ala-Gly) (#375).
- HELM exchange edge covers residue/base modifications, N/C terminal
  caps, and reversed directions in both directions: `[dX]`, `[Ac-Ala]`,
  `[Ala-NH2]`, `[N=...]`/`[C=...]`, `d(C(m6A))P`, `R(U(m))P`; reversed
  peptide/nucleic directions write in chemical order (#374).
- Biologic identity: `sequence-sha256` over the canonical AsciiChem
  Text form plus `helm` for peptides and nucleic acids (offline, no
  engine); `identity --expand` expands peptide, nucleic-acid, and
  fixed-`n` polymer nodes (atom cap 256) to a discrete molecule and
  derives InChI/InChIKey through the configured engine (#373).

### Fixed

- Polymer expansion rejects annotated atoms (ring closures, isotope,
  charge, radicals, atom maps, and other annotations) instead of
  silently dropping them; HELM ingest rejects whitespace in base
  modifications (#377).

## [1.2.20.25] - 2026-12-30

### Fixed

- Crystal and spectrum parameter strings trim their keys and skip
  empty keys: `crystal( a = 1 )` parses as `a=1` and
  `spectrum[nmr](=1)` carries no parameter — the cross-runtime
  parameter contract settled by the differential fuzz. The two
  builders now share one `parse_params` (#338).

## [1.2.20.24] - 2026-12-30

### Fixed

- Below-only reaction conditions render canonically as `[][below]`
  (`A <=>[][only-below] B`): an empty above bracket is an absent
  condition, not the literal text `[]`, and the Text formatter keeps
  the empty above bracket so the below side survives a re-parse — both
  for reactions and cascade leg arrows (#334, #335).

## [1.2.20.23] - 2026-12-30

### Changed

- Dependency floors raised to the magnus 0.9.5 train (#328): parsanol
  1.8.33.1 (magnus 0.9.5 from crates.io — the Ruby 4.1 64-bit Windows
  `rb_len_t` fix upstream, dropping the vendored 0.9.4 patch), lutaml
  0.12.63 (magnus 0.9.5), moxml 0.6.88, plurimath 0.12.41, relaton
  3.1.70, yeptris 0.6.121.

## [1.2.20.22] - 2026-12-29

### Fixed

- Invalid embedded AsciiMath (for example `` `K_c = P]/[R]` ``) now
  raises `AsciiChem::ParseError` instead of leaking Plurimath's raw
  `Parslet::ParseFailed` — caught by the nightly mutation fuzz; the
  wire path (`from_model_json`) raises the same error (#326).

## [1.2.20.21] - 2026-12-28

### Changed

- Dependency floors raised to the latest releases (#319): chemicalml
  0.4.6, elkrb 2.0.5, lutaml 0.12.56, mml 2.4.24, moxml 0.6.84,
  parsanol 1.8.26 (the GVL release), relaton 3.1.69, plurimath 0.12.39,
  yeptris 0.6.120.
- Worker Ractors now scale: since parsanol 1.8.23 the native parse runs
  under `rb_thread_call_without_gvl` (parsanol-ruby#773). Measured from
  a clean 4-core runner (Ruby 4.1.0, parsanol 1.8.26.1, 200 parses):
  2 Ractors 2.35×, 4 Ractors 1.86×; the `Ractor benchmark` workflow
  (`workflow_dispatch` + weekly) runs the same benchmark from CI
  (#316–#318, benchmarks/README.md).

## [1.2.20.20] - 2026-12-26

### Added

- CI hardening (#309–#312): a `ruby-head` canary leg in the test
  matrix (`continue-on-error`), a `published-smoke` job that installs
  the released `asciichem` and `chemomer` gems from RubyGems in a clean
  GEM_HOME on Ruby 3.3–4.1 and drives the library, CLI, native InChI
  engine and a worker Ractor, a nightly readiness workflow
  (`.github/workflows/nightly.yml`, fresh dependency resolution on 4.1
  and `ruby-head`), and `benchmarks/ractor_benchmark.rb` (main Ractor
  vs 2/4/8 workers; parallel parsing did not scale yet — the native
  PARG parse held the GVL, parsanol-ruby#773 (fixed in 1.2.20.21).

### Fixed

- The smoke jobs no longer pass `--force` to `gem install`: it bypasses
  `required_ruby_version` and on 4.1 installed prism 2.3.0's platform
  gem (capped `< 4.1.dev`), after which the installed CLI's
  `Gem.finish_resolve` failed. The lutaml-model executable conflict
  that originally required `--force` is gone (loc_marc 0.2.4 no longer
  depends on lutaml-model).

## [1.2.20.19] - 2026-12-26

### Changed

- The `lutaml` floor is `~> 0.12.48` — the first release whose platform
  gems carry Ruby 4.1.0-final builds (lutaml#1945), so every dependency
  of the gem installs precompiled on 4.1 (#302).

## [1.2.20.18] - 2026-12-26

### Changed

- The Ruby 4.1 CI leg is required: setup-ruby v1.350.0 lists Ruby 4.1.0
  and parsanol 1.8.21.6 ships its 4.1 MRI bundle (ABI 8), and the leg
  passes on 4.1.0 final (4410 examples, 0 failures). README drops the
  informational note.

## [1.2.20.17] - 2026-12-26

### Changed

- Ruby 4.1 joins the CI test matrix (#302): the leg is
  `continue-on-error` until three upstream items land — parsanol's
  4.1 MRI bundle (parsanol-ruby#736; without it the FFI tier lacks
  `Native._register_grammar`), lutaml's 4.1.0-final platform build
  (lutaml#1936), and `ruby/setup-ruby` listing 4.1.0 (the leg resolves
  to the latest 4.1.x it knows, today the preview). The suite passes on
  4.1.0 with parsanol and lutaml built from source (4410 examples, 0
  failures), so the gem needs no code change. README states the Ruby
  3.3–4.1 range.

## [1.2.20.16] - 2026-12-25

### Changed

- The `elkrb` floor is `~> 2.0.3` — the first release whose layout
  registry and option constants are shareable (claricle/elkrb#119) —
  so the structural SVG, the laid molfile writer and the InChI
  identity pipe run in a worker Ractor on every elkrb in range. The
  Ractor spec's capability probe for them is gone; the examples run
  unconditionally.

## [1.2.20.15] - 2026-12-25

### Fixed

- The structural SVG refused to render in a worker Ractor even on
  elkrb 2.0.3 (whose layout registry is now shareable,
  claricle/elkrb#119): `Formatter::StructuralSvg::BondRenderer::RENDERERS`
  was a shallowly frozen hash, so its strategy Procs stayed
  unshareable and the first bond raised `Ractor::IsolationError`. The
  table is now global content through `Global.freeze`
  (`Ractor.make_shareable`). With elkrb 2.0.3 the three previously
  gated surfaces — `to_structural_svg`, the laid molfile writer and
  the InChI identity pipe — run in a worker; the Ractor spec examples
  stay capability-gated because the gemspec's range still admits
  older elkrb (#292). README and ARCHITECTURE follow.

## [1.2.20.14] - 2026-12-25

### Fixed

- A live resolver lookup from a worker Ractor on Ruby 3.3 raised the
  stdlib's `Ractor::IsolationError` on `Timeout::State::GLOBAL_STATE`
  (net/http opens its connection under `Timeout` there; Ruby 3.4 lifted
  it). `Resolver::NetFetch` now raises an `AsciiChem::Error` that says
  what to do — resolve once on the main Ractor and let the cache serve
  the workers, or inject a `fetch:` transport (#293). Spec and README
  follow.

## [1.2.20.13] - 2026-12-25

### Added

- `AsciiChem.warm_for_ractors!` — the main-Ractor warm-up that makes
  every public surface run in worker Ractors: it publishes the
  first-use global content (the PARG grammar handle, the CML schema
  registration, the linter and wire registries, the chemomer FFI
  bindings when an engine resolves), exercises the first-use loaders,
  then deep-resolves the gem's autoload tree and lutaml's / yeptris's
  lazy autoloads (Ruby 3.3 forbids autoload in a non-main Ractor). No
  network; `embedded_math: false` skips the slowest part. Workers now
  also run CML, the resolver and citation over a recorded transport or
  the cache, and the RInChI text edges (#290). The elkrb-backed layout
  surfaces (structural SVG, the laid molfile writer, the InChI
  identity pipe) stay main-Ractor-only until claricle/elkrb#119 lands
  (#292); a live network lookup in a worker needs Ruby 3.4+ (#293).
- `Rinchi::NativeEngine#identity(reaction)` — the engine contract
  `Rinchi.identity_for` drives, answering the binary engine's
  `Identity` shape with headerless keys (#291).

### Fixed

- `Resolver::Adapter`'s class-body DSL values (`source_name`,
  `supports`) are deep-frozen global content, so `Resolver.resolve` and
  `Citation.for_molecule` run in worker Ractors (#289). The `relaton`
  floor moves to `~> 3.1.66` (its Sanitizer tables became shareable
  there).
- The MathML graft restates the MathML namespace on every grafted
  embedded-math node once the tree is assembled: moxml 0.6.65+ (Nokogiri
  namespace reconciliation on attach) dropped the explicit declaration
  the corpus golden carries.

## [1.2.20.12] - 2026-12-23

### Changed

- The `lutaml` floor is 0.12.39 — the release carrying the float fix
  (wire-aliased `:float` attributes serialize as JSON numbers in the
  native KV lane, lutaml#1811), which clears the resolver-replay
  conformance failures.
- The dead pre-PARG `lib/asciichem/grammar_rules.rb` is archived
  (`archive/grammar_rules.rb`) and its stale `autoload :GrammarRules`
  removed (#273); `archive/` is kept out of the gem and of RuboCop.

## [1.2.20.11] - 2026-12-23

### Added

- The Ractor boundary is a Context architecture. `AsciiChem::Global`
  holds the read-only content every Ractor may read: the tables
  (bond kinds, arrows, brackets, cell labels, elements, valences,
  citation profiles, CML handlers, the wire registry, the artifact
  path) deep-frozen at load, and the few values published explicitly
  from the main Ractor — the native grammar handle (an immutable
  Integer), the chemomer FFI binding modules (stateless C entry
  points) and the resolver / identifier / linter registries
  (copy-on-write). `AsciiChem::Context` holds everything else
  per-Ractor and never shares it: the grammar and transform
  instances, the layout backend, the resolver cache, the diagnostic
  short names. `Layout.backend =` configures the current Ractor only
  (nil restores the built-in); a worker write to Global raises.
  `AsciiChem::RactorState` is gone. The Ractor spec covers the wire
  form in a worker; the embedded-math worker example is gated on
  plurimath 0.12.25, whose `require_dependency` raises in every
  worker Ractor (plurimath/plurimath#758).
- CI runs RuboCop against the `.rubocop_todo.yml` baseline
  (`inherit_mode: merge` for the excludes; the double-quote
  convention is stated in `.rubocop.yml`).

### Fixed

- `Model::Molecule#to_s` is public again — `Formula#to_s` raised
  `NoMethodError` on every formula (#271).
- `formatter/mathml.rb`: a mis-indented `each` line and a
  `respond_to?` duck check replaced by the `Lutaml::Xml::Element`
  type check (#275).

### Changed

- `Yeptris::JSON` replaces the `json` gem throughout (the wire
  adapter, the CLI, the resolver caches and sources, the specs);
  `yeptris ~> 0.6.114` is a dependency and the unused `Grammar`
  autoload is gone.
- The dependency floors: lutaml 0.12.36, mml 2.4.16, moxml 0.6.63,
  parsanol 1.8.20, relaton 3.1.59, plurimath 0.12.24, yeptris 0.6.117.
- CI runs the test matrix on Ruby 3.3, 3.4 and 4.0 (#277); the README
  documents the Ractor contract.
- The CHANGELOG carries the 1.2.16.2–1.2.20.10 entries that had been
  skipped (#276).

## [1.2.20.10] - 2026-12-22

### Added

- Ractor support: worker Ractors parse and render AsciiChem on their
  own. `RactorState` (a per-Ractor store via `Ractor.current[]`)
  replaces the class-level memos (`Model::Node.short_name`,
  `Layout.backend`), and `RactorState.share` deep-freezes the
  read-only tables and registries (bond kinds, arrows, brackets, cell
  labels, elements, valences, citation profiles, CML handlers, RINChI
  exports, wire registry, linter checks) so worker Ractors may read
  them. The PARG engine publishes its native grammar handle from the
  main Ractor; a worker Ractor parses through Parsanol's handle FFI
  entry, builds its own Grammar and Transform instances, and converts
  native failures through `raise_native_parse_error`.
- Call `AsciiChem.parse` once on the main Ractor before spawning
  workers (the warm-up publishes the handle and the autoloads).
  Surfaces still blocked upstream are excluded from the Ractor spec:
  `to_cml`, `to_model_json`/`from_model_json`, `to_structural_svg`,
  embedded math.

## [1.2.20.9] - 2026-12-21

### Changed

- The plurimath floor is 0.12.20 (Moxml only; ox removed).

## [1.2.20.8] - 2026-12-20

### Changed

- The CLI picks up the native chemomer engine without flags.

## [1.2.20.7] - 2026-12-20

### Changed

- The native engines resolve the precompiled `chemomer` gem's bundled
  cdylib: `CHEMOMER_LIB` still wins when set, otherwise
  `ChemomerLib.resolve` asks the installed gem for its bundled engine
  (`Chemomer.bundled_lib`), so `gem install chemomer` plus
  `NativeEngine.new` needs no Rust toolchain.

## [1.2.20.6] - 2026-12-18

### Changed

- The dependency floors are at the tip: chemicalml 0.4.4, elkrb 2.0.2,
  lutaml 0.12.15, mml 2.4.12, moxml 0.6.57, parsanol 1.8.14,
  relaton-bib 2.1.9, plurimath 0.12.17, thor 1.5.0, json_schemer
  2.5.0.
- The citation layer rides relaton 3.1 (`Relaton::Bib`): the
  relaton-bib dependency and the 1.x compat seam are gone, and
  json_schemer moved from the gemspec to the Gemfile.
- The corpus pin rides asciichem-tests v0.35.0 and the identity corpus
  rides inchi-tests v0.3.77.

## [1.2.20.5] - 2026-12-12

### Fixed

- The stereo repair clears crowded fused-ring centres: the 3-ligand
  bunched-arc rescue swings a reserved ligand into the widest gap
  after the length-ratio gate, and a zero-step candidate skips to the
  next colliding neighbour.

### Changed

- CI pins chemomer 1.1.18 and inchi-tests v0.3.77 (the breadth21
  tranche).

## [1.2.20.4] - 2026-12-12

### Changed

- `lutaml` 0.12.x replaces `lutaml-model` 0.8.x.

## [1.2.20.3] - 2026-12-12

### Fixed

- The pooled writer speaks its components' ligand orders through their
  offsets: the ring-closure reordering parity survives the pooling,
  and a multi-component record's later components stop drawing their
  ring-closure centres mirrored.

## [1.2.20.2] - 2026-12-11

### Fixed

- An unmarked double bond crosses: the laid writer states the
  undefined E/Z the SMILES left unsaid (before, the geometry of a
  real-angle drawing defined the bond and the oracle read a phantom
  `/b`).

## [1.2.20.1] - 2026-12-11

### Changed

- The corpus ref rides asciichem-tests v0.34.0 (the four-heavy-ligand
  goldens).

## [1.2.16.3] - 2026-12-08

### Added

- The molfile writer draws the stereo construction over the SMILES
  semantic ligand order (`Atom#ligand_order` on marked centres).
- The molfile writer pools a formula's dot components into one file,
  and the reader splits a multi-component file's fragments.
- The molfile writer gains the opt-in elkrb stereo base
  (`layout: :elkrb`); `layout: true` stays byte-stable.
- The CI gains the identity engine posture: every identity spec runs
  live against the pinned chemomer build.

### Fixed

- The laid molfile writer reads its own drawings the way the
  perception will: the flat-drawing parity chooses every wedge,
  reserved ligands turn apart where a centre cannot read, and two
  ring digits on a chiral atom keep their digit order.
- The stereo repair moves neither the substituent nor the double-bond
  axis it reads against.
- The molfile atom line carries hydrogens on the valence column only;
  the reader perceives the hand off the wedges, and a centre that
  starts its SMILES component keeps RDKit's mark.
- The laid writer wedges a hypervalent centre on a single bond, and
  the reader leaves a stereo code on a multiple bond no stereo.
- The molfile property block wraps at eight entries a line, and a
  SMILES bracket atom carries exactly the hydrogens its brackets
  state.
- The no-layout E/Z placement refuses the degenerate axis; the writer
  never emits non-finite coordinates (#233).

### Changed

- Requires parsanol ~> 1.7.
- The corpus pin rides asciichem-tests v0.33.0.

## [1.2.16.2] - 2026-11-28

### Added

- The five-membered donation donors perceive their hydrogens.
- The mml-contract specs pin the MathML-4 graft shape.

### Fixed

- The CML gate lands on the fixture's expected text when the input is
  an alias spelling.
- The depiction family reports as a visible skip.

### Changed

- The corpus pin rides asciichem-tests v0.30.0 (full mathml and cml
  coverage, the MathML-4 goldens, the structure-text render goldens,
  the depiction tranche).
- The plurimath floor tracks the released MathML-4 output.

## [1.2.16.1] - 2026-11-25

### Fixed

- The LaTeX formatter emits the triple bond as the mhchem bond macro
  `\equiv{}` (as mhchem itself typesets `#`) instead of `\\equiv{}`
  — a LaTeX line break, not a bond.

## [1.2.16.0] - 2026-11-23

### Added

- The molecule-level phase — mhchem's tight parenthesised spellings
  `(aq)` / `(l)` / `(s)` / `(g)` — parse as first-class molecule
  state (`NaCl(aq)`, `Fe(s)`), round-trip verbatim in every
  formatter, ride the wire form, and carry through CML via the new
  `aci:phase` extension. Collision-free by case: `Fe(s)` is solid
  iron while `Fe(S)` stays a sulfur group; a spaced phase
  (`AgCl (aq)`) rejects. Closes the phase-states half of
  asciichem-ruby#214. Grammar contract v0.11.0 re-vendored; the
  model's molecule schema carries the phase (model v0.11.0).

## [1.2.15.0] - 2026-11-23

### Added

- The donation arrows `<=>+` (donation) / `<=>-` (removal) — mhchem's
  equilibrium electron-marker forms — parse as first-class arrow kinds
  and round-trip verbatim in every formatter. Closes the mis-parse
  hazard (`A <=>- B` previously re-tokenized as an equilibrium arrow
  plus a separate fragment) and the donation-arrow parity gap
  (asciichem-ruby#214). Grammar contract v0.10.0 re-vendored; the
  model's reaction arrow enum carries the kinds (model v0.10.0).

## [1.2.14.0] - 2026-11-21

### Added

- Authored-coordinate override spec: the pre-positioned rule (every
  atom carrying x2/y2 speaks its own geometry verbatim — the CML
  round-trip posture; partial authoring computes as before) has spec
  coverage, pinning the behavior the TypeScript and Python ports
  shipped (asciichem.github.io#125 step 3).
- The corpus pin rides asciichem-tests v0.20.0 (the smiles-family
  recorded-text column).

## [1.2.13.0] - 2026-11-20

### Fixed
- **The stereo parity loop closes** (asciichem-ruby#200, the #188
  branch projection, PR #208): the SMILES reader marks every edge's
  shape at the parse site and the linearizer partitions by the mark —
  branch subtrees emit as parenthesised groups at their root (the
  aspirin ester wires correctly), atoms keep creation order, and
  shape-less producers (molfile, CML) ride the flat rule. With the
  branch-grouped model the writer's parity inversion becomes the
  identity, so the verbatim TH1/TH2 store closes
  parse → write → parse with no compensation pass. The CML restore
  reads ring transport from digit pairing (`aci:ringClosures` on both
  endpoints) instead of a positional-gap guess. All twelve documented
  checkpoint failures closed: the store contract, alanine/cyclic
  round-trip stability, enantiomer distinctness, the molfile parity
  field, the group attachment bond, the aspirin/para-quinone
  perception rows, and the PubChem resolver chirality. (The 1.2.12.0
  release carried this entry but shipped BEFORE the fix's merge —
  that gem is a version ride only; this release carries the code.)

## [1.2.12.0] - 2026-11-19

### Notes
- Version ride released ahead of its described fix (#208 merged
  after this gem shipped); the substance of the entry lives in
  1.2.13.0.

## [1.2.11.0] - 2026-11-19

### Added
- **The depiction placer** (asciichem.github.io#125 step one): a
  chemistry-shaped deterministic 2D layout, available as
  `Layout.layout(molecule, algorithm: "depiction")`. Rings place as
  regular polygons; fused rings fit rigidly to their shared atoms
  (the first ring keeps its geometry); spiro centres orient the new
  ring away from the placed region; chains grow as ±60° zigzags with
  collision-avoiding substituent placement. Every bond renders at
  exactly the standard bond length and the output is deterministic
  across runs. The default structural-SVG algorithm is unchanged in
  this release — the placer is opt-in.

## [1.2.10.0] - 2026-11-19

### Added
- **The adduct** (asciichem-ruby#202, grammar v0.9.0): mhchem's
  middle-dot connective at the formula level. `CuSO4 . 5H2O` parses
  as one n-ary `Adduct` node (the components map one-to-one onto the
  InChI multi-component layers; each coefficient carries its
  multiplicity). The ASCII spelling is the period with whitespace on
  both sides; the literal `·` is the mhchem alias; the UNspaced
  period stays radical-suffix territory — all three readings resolve
  by construction. Renderers: canonical text ` . `, MathML `·`,
  HTML `&middot;`, LaTeX `\cdot`, linear SVG `·`. Wire: the
  `adduct` node (model v0.9.0, in-train). CML: the aci: text
  channel (`<aci:adduct>`), re-parsed on read. Rides the
  grammar-v0.9.0 artifact.

## [1.2.9.0] - 2026-11-19

### Added
- **The atomic-number isotope prefix** (asciichem-ruby#201, grammar
  v0.8.0): mhchem's left-subscript isotope component. `^227_90Th`
  carries isotope 227 AND atomic number 90. Non-breaking by
  construction — the atomic number only arrives attached to a
  `^`-mass prefix (the standalone `_90Th` keeps its legacy isotope
  reading; after the element `_digits` stays a subscript). MathML
  emits the prescript pair (Z under A), LaTeX mhchem's combined
  form, HTML the subscript, text the authored `_90`. **The payoff:**
  the linter's isotope check now errors when a stated atomic number
  contradicts the element's real Z. The wire grew `atomicNumber`
  (model v0.8.0 in the same train); CML carries it via
  `aci:atomicNumber`. Rides the grammar-v0.8.0 artifact.

## [1.2.8.0] - 2026-11-19

### Added
- **The molecule-level state mark** (asciichem-ruby#199, grammar
  v0.7.0): the mhchem phase glyph. `AgCl v` is the precipitate mark
  (typeset ↓), `AgCl ^` the gas mark (↑). Whitespace-separated and
  lowercase-only — never colliding with a vanadium atom, and the
  tight `^` forms keep their binding (`AgCl^14C`, `Ca^2+`; `Ca ^2+`
  rejects at parse). Renderers: text preserves the authored glyph
  (the round-trip contract), MathML typesets ↓/↑, HTML the entities,
  LaTeX `\downarrow`/`\uparrow` (mhchem's own form), linear SVG the
  unicode arrow. CML carries the state through the `aci:state`
  side-channel (three-way round-trip holds). **Documented loss:** the
  v1 wire schema has no molecule-state field yet — the wire JSON
  round-trip drops it until the schema grows the field (spec'd in
  `state_marks_spec.rb`). Rides the grammar-v0.7.0 artifact.

## [1.2.4.0] - 2026-11-17

### Changed
- **The gem re-syncs onto the engine line.** The scheme is
  `{engine-semver}.{runtime-increment}` — the first three segments
  track the asciichem-rs engine the gem rides. The 1.1.0.x line had
  drifted (the engine moved to 1.2.x without the gem following); this
  release re-anchors: asciichem-rs **1.2.4** → gem **1.2.4.0**, the
  same content 1.1.0.5 shipped (the standalone structure reference,
  grammar v0.6.0, the corpus v0.13.0 pin). Going forward every engine
  release carries the runtimes on its own semver — the chemomer
  bindings' pattern (1.1.5.0 riding engine 1.1.5).

## [1.1.0.5] - 2026-11-17

### Added
- **The standalone structure reference** (grammar v0.6.0,
  asciichem-rs#45): `@smiles("...")` standing alone is an ingest
  edge — the annotation carries the structure in, the model is the
  molecule this runtime's own SMILES reader produces; it renders,
  cites, and derives identity like any other structure. The attached
  form (`molecule @smiles("...")`) is unchanged: there the value
  stays the identifier annotation. The reference syntax itself is an
  ingest boundary (the canonical text of `@smiles("CCO")` is the
  expanded `C-C-O`, the molfile-ingest posture); other sources and
  dot-disconnected components reject with guidance.

### Changed
- The conformance corpus pin moves v0.12.0 → v0.13.0: the
  structure-reference family (6 cases + 3 rejects) with the recorded
  text and identity columns; the runner's text-parity gate rides.

## [1.1.0.4] - 2026-11-17

### Fixed
- **Aromatic bracket hydrogens survive the identity pipe.** The V2000
  H-count column is oracle-ignored and the valence derivation does
  not hand aromatic atoms their H, so a pyrrole's `[nH]` read one
  hydrogen short through the molfile transport (#181 — found by the
  corpus identity recording's three-leg disagreement). The molfile
  writer now materializes aromatic carriers' bracket H as explicit H
  atoms (the `[2H]` posture); non-aromatic carriers are untouched —
  their H derive by valence everywhere and the recorded corpus
  molfiles pin their bytes. The engine legs agree on pyrrole:
  `C4H5N` through both the direct SMILES read and the pipe.

### Changed
- The conformance corpus pin moves v0.11.0 → v0.12.0: the smiles
  identity intersection grows to 28 (aromatic-nh via this release's
  transport fix; ferric-plusplus-alt via chemomer 1.1.5's
  repeated-sign charge spelling).

## [1.1.0.3] - 2026-11-17

### Changed
- **The parg engine opts into the pending diagnostics policy.** The
  parse seam passes `diagnostics_policy: :pending` (parsanol 1.5.3.1,
  the rs#498 v2 surface: note-ordered inline labels with parse-end
  materialization — observable-identical to the legacy surface by
  contract). The full 2,469-example suite is byte-exact with the
  policy on and every `AsciiChem::Error` message spec unchanged; the
  parse bench records wall-clock parity (±5% across the case set —
  the policy's allocation win lives in the engine's Rust-side
  mallocs, which the Ruby-side decode/adapter layer dominates at
  this pipeline's scale). The gemspec floor moves to
  `parsanol >= 1.5.3.1`, the first release carrying the
  `PARG::Artifact#parse` policy passthrough (parsanol-ruby#527).

## [1.1.0.2] - 2026-11-15

### Fixed
- **Balance and charge-balance count braced subscripts and nested
  coefficients.** `H_{2}` counted as 1 atom (subscripts were read
  with `to_i`, which stops at the brace), so `2H_{2} + O_2 -> 2H_2O`
  was reported unbalanced and `H_{2}O` produced the Hill formula
  `HO`. New `Atom#subscript_count` strips the braces and returns nil
  for non-integer subscripts (`{x}`, `{0.95}`) — reactions with a nil
  count are skipped by the balance checks rather than flagged.
  Both checks also dropped the coefficient of a molecule inside a
  group (`Cu(2H_2O) -> Cu + 2H_2O`); the coefficient now applies at
  each level.

## [1.1.0.1] - 2026-11-15

### Added
- **The RInChI reaction-identity transport.** `AsciiChem::Rinchi`
  gains the chemomer engine surface mirroring `asciichem::rinchi`:
  `derive_from_rxnfile` / `derive_from_rdfile` produce the five
  engine-verbatim identity lines, `decode` recovers the reaction's
  components and direction flag from a RInChI string. Opt-in through
  `Rinchi::NativeEngine` (the chemomer cdylib via `CHEMOMER_LIB`),
  same posture as the identity derivation's native engine. The
  conformance corpus's 36-case `rinchi` family gates both postures.

## [1.1.0.0] - 2026-11-15

### Changed
- **The gem rides the 1.1.0 engine.** The scheme is
  `{engine-semver}.{runtime-increment}`: the asciichem-rs engine's
  1.1.0 release carries the mechanisms step graph, the five CML
  `aci:` channels + reaction conditions, the html/latex formatters,
  the crystal node, and grammar v0.5.0 — all gated in the engine's
  corpus run and consumed by this gem through the shared PARG
  artifact and the wire form. The gem's own surface is unchanged.

## [1.0.0.0] - 2026-11-13

### Changed
- **The gem renumbers onto the 1.0.0 engine.** The version scheme is
  `{engine-semver}.{runtime-increment}`: the asciichem-rs engine is
  1.0.0 and the gem's increment resets at the new engine major
  (maintainer's call). The 0.31.x line was the pre-Rust gem line;
  every future gem release derives from the engine semver. Was
  0.31.17.

## [0.31.17] - 2026-11-13

### Added
- The resolver clock seam: `resolve_all` and every adapter accept a
  `now:` ISO-8601 UTC timestamp (nil = the wall clock) that pins
  `retrievedAt` — recorded-fixture runs and the citation goldens that
  consume them compare byte-stably. Mirrors the asciichem-py seam of
  the same name.

### Changed
- The conformance runner gates the corpus 0.11.0 parity families
  (linter-expectations with engine posture + node matching, resolver
  replay, citation byte-goldens, the 22 CLI contracts); the CI
  corpus pin moves v0.8.0 → v0.11.0. Claims matrix: linter 27 run +
  3 posture skips, resolver 6/6, citation 4/4 byte-equal, CLI 22/22
  (asciichem-ruby#159).

## [0.31.16] - 2026-11-12

### Changed
- **The legacy parse engines are deleted.** The PARG artifact engine
  is the one engine: `AsciiChem.parse` goes straight through the
  checksummed asciichem PARG artifact (asciichem-parg) — the same
  artifact the Rust crate embeds. Removed: the parslet Parser, the
  parslet Transform wrapper, ParsletEngine, ParsanolEngine, the
  Engine selector + the ASCIICHEM_ENGINE seam, the `--engine` CLI
  flag, and the parslet gem dependency. The shared rule definitions
  the PARG transform consumes stay. 376 lines removed; suite 2327/0.
- The gemspec carries parsanol (~> 1.3) — the PARG runtime.

## [0.31.15] - 2026-11-12

### Fixed
- Common Chemistry speaks its real key contract (CAS's access
  email): `GET /direct-api/detail` with the token as the
  `X-API-KEY` header plus `x-origin` and `accept` headers — not
  the `apikey` query parameter 0.31.14 guessed. The key resolves
  from `COMMON_CHEMISTRY_API_KEY` or the token's stored location
  (`~/.config/cas-common-chemistry-api.key`); explicit nil means
  no key. Verified live: formaldehyde resolves from production.
- The fetch contract grows `get(url, headers = {})`; redirects
  keep the headers.

## [0.31.14] - 2026-11-12

### Added
- The Common Chemistry adapter accepts a user-provided API key:
  `CommonChemistry.new(api_key: ...)` or the
  `COMMON_CHEMISTRY_API_KEY` environment variable (sent as the
  `apikey` query parameter). CAS key-gated the API — without a key
  live lookups answer 401 and the resolver skips the source.

## [0.31.13] - 2026-11-11

### Fixed
- `Resolver.resolve_all` isolates source-level failures: a live probe
  found the Common Chemistry API now answers 401 without an API key
  (CAS key-gated the endpoint); with it registered by default, that
  401 raised through the multi-source fan-out and took the other
  sources down with it. A source-level error now skips that source —
  callers see what answered.

### Changed
- The README documents the full capability surface: structures,
  lint, local identity, resolution with provenance, citations, and
  the command line.

## [0.31.12] - 2026-11-11

### Changed
- CAS Common Chemistry resolves by default (maintainer decision:
  CC BY-NC 4.0 acceptable on by default). The adapter self-registers
  like the other sources; every result still carries the required
  attribution. `Citation.for_molecule` accepts a `sources:`
  allow-list so callers can keep resolution NC-free — the
  metanorma plugin exposes it as the `asciichem-sources` document
  attribute.

## [0.31.11] - 2026-11-10

### Added
- Dataset bibitems carry the resolver provenance as a
  `type="provenance"` note: retrieval source (and version, when
  recorded) plus the source's required attribution — CAS Common
  Chemistry results now carry the CC BY-NC 4.0 terms into the
  rendered document. `Provenance#note_text` renders the record; the
  note is suppressed when it would duplicate publisher/docidentifier.
  The Metanorma plugin and `asciichem cite` inherit it through the
  shared Citation path.

## [0.31.10] - 2026-11-05

### Changed
- The native engine binding points at the renamed **chemomer** crate
  (chemomer/chemomer): the dylib is `libchemomer.dylib` with
  `chemomer_*` symbols and `CHEMOMER_LIB` replaces `INCHI_RS_LIB`.
  Same contract, new spelling.
- moxml is pinned to the 0.6 line from 0.6.1 (resolves to 0.6.2);
  the full suite runs green against it.

## [0.31.9] - 2026-10-24

### Added
- `AsciiChem::Inchi::NativeEngine`: the identity engine drives the
  native inchi-rs Rust engine through its C ABI (model → molfile →
  identifier + InChIKey). The library is an external artifact built
  from the inchi-rs checkout and located via `INCHI_RS_LIB`; the
  `ffi` gem loads lazily, so the core gem stays dependency-free.
  Opt-in registration matches the BinaryEngine:
  `AsciiChem::Inchi.engine = AsciiChem::Inchi::NativeEngine.new`.
- The install guide mentions the native path alongside the IUPAC
  binary.

## [0.31.8] - 2026-10-22

### Fixed
- The SMILES writer joins the strict structure decline (a line
  missed in 0.31.7's staging): `to_smiles` no longer silently
  fragments undashed text — `C1=CC=CC=C1` declines with guidance
  like the molfile writer.

## [0.31.7] - 2026-10-22

### Fixed
- **InChI engine matches the distributed binary's real contract**
  (found by the TODO.v2/16 oracle work): `-STDIO` is not part of the
  standard `inchi-1` interface — the engine now stages the molfile to
  a temp file and reads the output file, the same shape as the RInChI
  engine. Verified against the brew 1.07.5 build.
- **Tetrahedral stereo actually reaches the oracle now**: the writer
  emits a wedge on the stereocentre's first bond (TH1 up, TH2 down);
  the V2000 atom-parity field alone is ignored by `inchi-1` for 2D
  input, so the previous parity-only claim never produced stereo
  InChIs. Enantiomers now derive distinct standard InChIs
  (`N[C@H](C)C(=O)O` → the published L-alanine key), gated by the
  real-binary spec (`ASCIICHEM_INCHI_BIN`).
- **Molfile round-trip folds chirality wedges back**: a wedge/hash
  bond on a parity-chiral atom reads as the plain single bond it was
  written from, instead of re-entering the model as a wedge/hash
  bond kind.
- **Structure writers decline formula-style adjacency instead of
  silently fragmenting**: `CCO` and undashed mixtures
  (`C1=CC=CC=C1` — only its double bonds + one ring closure are
  explicit) used to write disconnected graphs and garbage SMILES;
  `Structure::Graph.build!` now declines with guidance while the
  tolerant `build` stays available to the linter. SMILES-ingested
  models are unaffected (their branch reconnection crosses as a
  ring-closure digit, so the graph is connected).

## [0.31.6] - 2026-10-21

### Added
- **Mechanism wire ingestion** (TODO.v2/13 item 4): `from_model_json`
  restores mechanisms — steps return as canonical reaction text, flows
  and spectators intact; cascade steps have no wire form and raise
  instead of silently flattening. Mechanism round-trip is asserted
  corpus-wide (the `modelJsonRoundTrip` flag is gone).

### Changed
- **BalanceCheck diagnostics carry structured details**: each
  imbalance reports `element => [reactants, products]` deltas for
  every element whose counts differ, alongside the message.
- **RInChI engine matches the real `rinchi_cmdline` contract**
  (validated end-to-end against the IUPAC binary built from source):
  the RXN file is the positional argument (no flags), direction-distinct
  identities for a reaction and its reverse.
- Hermetic CI: the conformance corpus is pinned (`CORPUS_REF: v0.8.0`)
  and the schema re-vendor script defaults to the released
  asciichem-model tag (v0.6.0) — CI inputs no longer float at `main`.

## [0.31.5] - 2026-10-20

### Changed
- Aromaticity perception is now **Hückel counting** (TODO.v2/13 item 2,
  finishing the documented later slice): 5- and 6-membered cycles
  count π electrons — in-system double = 1, lone-pair donor
  (N/O/S/P/Se/As) with no double = 2, exocyclic-double carbon = 0 —
  and are aromatic at totals 6 or 10. Charged rings decline;
  aromatic-flagged rings are taken as stated. Furan, pyrrole, and
  thiophene are perceived from Kekulé bond orders; quinones remain
  excluded, as do four-π and three-membered rings.
- Canonical SMILES covers the five-membered heteroaromatics:
  `C1=COC=C1` → `c1cocc1`, `C1=CNC=C1` → `c1c[nH]cc1`,
  `C1=CSC=C1` → `c1cscc1`. A perceived pyrrole nitrogen is written
  `[nH]` (bare aromatic `n` implies no hydrogen); inferred heteroatom
  hydrogens apply only to rings perceived from Kekulé orders, so
  source-aromatic thiophene never gains a phantom H.
- Corpus contract 0.8.0 (`asciichem-tests`): Hückel fixtures for
  furan/pyrrole/thiophene, cyclopentadiene and cyclopropene pinned as
  not aromatic, plus `canonicalSmiles` expectations. TS and Python
  parity merged; the Python writer also emits `H0` for stated-zero
  hydrogens.

## [0.31.4] - 2026-10-20

### Changed
- Canonical SMILES now consumes the perception pass (item 2): atoms
  in perceived aromatic rings are written lowercase with implicit ring
  bonds, so Kekulé input canonicalizes — `C1=CC=CC=C1` → `c1ccccc1`,
  aspirin → `CC(=O)Oc1ccccc1C(=O)O`. Canonical-form stability is a
  fixed point (`write(parse(write(x))) == write(x)`); composition and
  connectivity are preserved. Perception's sp2 rule now requires the
  double-bond partner to itself be in a ring, keeping quinone rings
  Kekulé — the guard that makes aromatic canonicalization chemically
  safe. Corpus contract 0.7.0 (`canonicalSmiles` fixture field).
- `Molecule#stoichiometric_coefficient` is the single coefficient
  rule shared by `Reaction#stoichiometry`, `BalanceCheck`, and
  `element_counts`.

### Added
- Mechanism electron-flow markers (item 4, slice 4c): a step value may
  carry `| flow: SOURCE > TARGET` clauses (semicolon-separated),
  typed as `Mechanism::Flow`, carried by `MechanismGraph`, emitted on
  the wire (`MechanismStep.flows`, asciichem-model v1 additive), and
  re-emitted in canonical text. Malformed clauses raise; nothing is
  dropped.
- Depiction backends (item 7): `AsciiChem::Layout.backend` lets a
  depiction engine (RDKit, CDK, a Rust layout core) replace the
  built-in elkrb pipeline without touching the renderer or the model.

### Fixed
- Mechanism wire emission: the adapter passed raw step/spectator
  strings to the reaction serializer, so `Mechanism#to_model_json`
  had never worked. Steps and spectators are now parsed with the same
  grammar; spectators that are not valid AsciiChem raise clearly.
- Test isolation: the CLI `--engine parsanol` spec leaked the engine
  selection into later examples.

## [0.31.3] - 2026-10-20

### Added
- Perception in the shared corpus (TODO.v2/13 item 2, slice C):
  implicit hydrogens order aromatic bonds at 1.5 (Hückel) and declare
  a value only when a default valence fits integrally — so
  `c1ccccc1` and `C1=CC=CC=C1` perceive identically, and
  aromatic-schematic fusion atoms decline rather than invent. Gated
  by `fixtures/perception.json` in all three implementations.
- Structured condition entries (item 4, slice 1):
  `Conditions#entries` derives typed `cat:`/`solv:`/`reag:` entries
  (semicolon-separated) from the verbatim bracket text; free text and
  unknown prefixes stay lossless, and the wire form is unchanged.
  `ReactionRoles` prefers explicit roles over the above/below
  heuristic.
- Reaction stoichiometry as model data (slice 2):
  `Reaction#stoichiometry` and `Molecule#stoichiometric_coefficient`
  — one coefficient rule shared by the reaction, `BalanceCheck`, and
  composition counting.
- Mechanism step graph (slice 4a): `MechanismGraph.for` derives
  parsed steps, catalysts (species on both sides), and inter-step
  links from the verbatim `mechanism{}` entries.
- Reaction identity via RInChI (slice 4b): `Rxn::Writer` emits MDL
  RXN V2000 and `Rinchi::BinaryEngine` wraps the opt-in `rinchi-1`
  binary (install guidance, `EngineMissingError`, nothing vendored).
- Molfile stereo (L3 slice 6): `Atom#chirality` crosses as MDL atom
  parity and stated hydrogens as the H-count field, so the identity
  pipe derives stereoisomer-distinct InChIs; `IdentityCrossCheck`
  covers stereo-layer mismatches.

### Fixed
- SMILES writer ring-closure emission (#103): a closure-bearing
  child continues the chain, so the digit lands at the end of the
  traversal — `parse(write(parse(s))) == parse(s)` and writer
  stability now hold for ring structures such as `C1=CCC(C)C(C)C1`.
- SMILES writer rendered stated zero hydrogens as a bare `H` (one);
  it now emits `H0`.

## [0.31.2] - 2026-10-20

### Added
- `Reaction#stoichiometry` (TODO.v2/13 item 4, slice 2): the
  coefficients are already model data; the reaction now exposes them
  normalized — per side, coefficient-free canonical species text to
  integer (absent coefficient = 1, duplicate species sum). Pure
  model read; wire format unchanged.
- OPSIN source adapter (item 3): name-to-structure derivation via
  the OPSIN service, feeding the resolver pipeline
  (`AsciiChem::Resolver::Opsin`).
- Reaction role hints (item 4, slice A): `ReactionRoles.roles_for`
  classifies conditions into catalyst/solvent/reagent hints per the
  above/below-arrow convention.
- The perception pass (item 2): `AsciiChem::Perception` derives
  implicit hydrogens and aromatic rings as pure model services; the
  ValenceCheck linter consumes it.
- Differential conformance harness (item 5): 300 seeded generated
  cases shared through asciichem-tests (`corpus/generated/models.json`),
  exercised by the Ruby property suite and by TS/PY gates.

## [0.31.1] - 2026-10-20

### Changed
- `chemicalml` floor raised to `~> 0.4` (from `~> 0.3.0`, which
  excluded the current line): the 0.4 line carries the CML
  content-model completions and the Ruby 4.0 logger fix. Validated
  2024/2024 under both parse engines against chemicalml 0.4.1.
  Gemfile dev: `parsanol ~> 1.3.94` (the PARG artifact runtime the
  `:parg` engine requires), validated against 1.3.95.

## [0.31.0] - 2026-10-19

### Changed
- elkrb floor raised to `~> 2.0` (from `~> 1.0`): the layout stack
  migrates to elkrb 2.0's option-based API — the graph-level
  `LayoutOptions` object is gone and the algorithm flows through
  `Elkrb.layout(graph, algorithm:)` (the call site already passed
  it). Full suite (2024 examples: structural-SVG goldens included)
  green under both parse engines on elkrb 2.0.0; layered remains
  the default algorithm and output is unchanged byte-for-byte.

### Added
- The `:parg` engine (opt-in, third): parses through the compiled
  PARG artifact of the AsciiChem grammar — vendored from
  asciichem-parg (`lib/asciichem/engine/parg/asciichem.json`,
  version-pinned, drift fails loudly) — and adapts its parse trees
  to the same shapes the shared `TransformRules` consume. The full
  suite (2024 examples: round-trip conformance, L2 MathML goldens,
  CML three-way, edge cases) passes byte-identically under
  `ASCIICHEM_ENGINE=parg`, the shared corpus gates 221/221 with
  model equality against the reference engine, and the workload
  benchmark runs ~2.7x parslet. `AsciiChem::Engine.use(:parg)` or
  `ASCIICHEM_ENGINE=parg`; requires parsanol ≥ 1.3.94 (PARG),
  still a soft dev dependency. Repetition flattening follows
  parslet's own hash-only semantics (parsanol-ruby#231/#232), so
  the grammar captures every structural rule and the engine's
  tree adapter unwraps the wrappers into the DSL shapes; a
  capture-completeness gate fails any grammar edit that leaves a
  trailing literal uncaptured (`benchmarks/parg_recheck.rb` is
  the standing gate).

## [0.30.1] - 2026-09-23

### Fixed
- Groups attached by an explicit bond no longer re-spell through
  CML round-trip: `CC(=O)O` came back as `CC=(O)O`. The CML
  rebuilder left the attachment bond outside the reconstructed
  group; the grammar keeps it inside (the inner molecule starts
  with the bond), so the rebuilder now pulls an adjacent preceding
  Bond into the group. Affects text syntax and SMILES ingestion
  alike; regression specs cover single/sibling bonded groups,
  multi-atom groups, and aspirin stability across double
  round-trips.

## [0.30.0] - 2026-09-22

### Changed
- The XML layer migrates from Nokogiri to
  [moxml](https://github.com/lutaml/moxml) — the adapter layer the
  rest of the lutaml ecosystem (chemicalml, CML wire, metanorma
  gems) already uses, so AsciiChem follows the consumer's
  configured XML backend instead of pinning one. The gemspec
  dependency changes accordingly (`nokogiri ~> 1.18` out, `moxml
  ~> 0.5` in). MathML output is byte-identical to 0.29.3: the L2
  corpus goldens pass unchanged, including empty-element
  compaction and the `<?xml?>` declaration.

## [0.29.3] - 2026-09-22

### Changed
- Dependency floors raised to the corpus-validated versions,
  expressed pessimistically (`~>`): `lutaml-model ~> 0.8` (from
  `>= 0.8, < 2`), `relaton-bib ~> 2.1` (from `>= 0.1, < 3`),
  `plurimath ~> 0.11`, `nokogiri ~> 1.18`; `chemicalml`, `elkrb`,
  `mml`, `parslet`, `thor` unchanged. Full suite green under the
  raised floors (1985 examples).

## [0.29.2] - 2026-09-17

### Changed
- `relaton-bib` constraint widened to `>= 0.1, < 3`: asciichem now
  co-resolves with current metanorma gems (metanorma-standoc and
  friends require relaton-bib 2). The citation track speaks both
  major lines through a single `Citation::RelatonApi` seam —
  relaton-bib 1 (`RelatonBib`) and relaton-bib 2
  (`Relaton::Bib` typed models) both build and serialize the
  dataset-type bibitems; profile data is version-independent.
- nil resolver links no longer emit an empty `<uri>` element.

## [0.29.1] - 2026-09-16

### Added
- CLI `convert --engine parslet|parsanol` selects the parsing engine
  per invocation (parslet stays the default); absent parsanol gem
  exits 6 with install guidance. The ASCIICHEM_ENGINE env var keeps
  working for programmatic selection.

## [0.29.0] - 2026-09-15

### Added
- Opt-in Parsanol parsing engine (TODO.impl 63/64; parsanol-ruby#25):
  `AsciiChem::Engine.use(:parsanol)` runs the SAME grammar and
  transform (extracted into backend-neutral GrammarRules /
  TransformRules modules) over Parsanol's Rust-backed
  parslet-compat layer - the full suite (1981 examples) passes
  identically under either engine, at ~2.4x parse speed
  (219 vs 90 i/s on the benchmark workload). Parsanol is a soft
  dependency (gemspec unchanged); absent gem raises guidance.
  ASCIICHEM_ENGINE=parsanol selects it for test runs.

### Changed
- Cascade legs are captured as one :segments repeat (the
  electron-config pattern) so every engine arrays them; parsanol
  merges - and overwrites - bare repeated sibling captures,
  silently dropping legs (reported upstream). Transform
  canonicaliser consumes the segments shape; spec'd for scalar and
  array forms.

## [0.28.2] - 2026-09-14

### Fixed
- Conformance reports now name the corpus version CI actually ran
  (derived from the cloned asciichem-tests tag) instead of a stale
  default. Pairs with asciichem-tests v0.4.0 (MathML golden suite).

## [0.28.1] - 2026-09-14

### Fixed
- Cascade transform is engine-agnostic: CascadeBuilder#canonicalise_hash
  wraps scalar arrow/products values instead of Array(hash), which
  enumerates a Hash. The parsanol 1.3.13 re-check (221/221 corpus-green
  through the unmodified grammar) surfaced the shape; parslet is
  unaffected. Spec'd for all three engine shapes.

## [0.28.0] - 2026-09-14

### Changed
- Embedded-math MathML now crosses through the mml gem
  (plurimath/mml) in both directions: Plurimath output is parsed
  into a typed Mml::V3 graph and re-serialized by the framework
  before grafting - replacing xpath surgery on the raw string.
  mml (~> 2.3) is now a direct dependency (previously transitive
  via plurimath).
- New spec contract: every emitted MathML (and every shared-corpus
  golden) parses back through Mml.parse - output is valid per the
  typed MathML contract model, not just well-formed XML.

## [0.27.0] - 2026-09-14

### Added
- Local InChI identity engine (TODO.impl 48 / TODO.v2 10): opt-in
  `AsciiChem::Inchi` abstraction over the IUPAC `inchi-1` binary
  (never reimplemented). `EngineMissingError` carries install
  guidance. `IdentityCrossCheck` linter compares annotated
  `@inchi`/`@inchikey` against the drawn structure (error with
  engine, one guidance warning without). CLI: `asciichem identity`.
- L2 MathML golden conformance: corpus suite pinned against the
  reference goldens; report claims the level.

### Fixed
- Electron-configuration MathML separator is a real U+00A0 (was a
  double-escaped entity artifact).
- Reaction conditions render in-place through the same MathML
  formatter (was serialize → reparse → graft, which leaked xmlns and
  reset indentation).
- Molecule stereo markers (`(R)-`, `(alpha)-`, …) survive the v1
  wire form (additive optional `stereo` field; paired with
  asciichem-model#13).

## [0.26.0] - 2026-09-14

### Added
- The cite syntax (TODO.impl 45): `@cite("pubchem")` on a molecule
  declares which source to cite it from; `Citation.for_molecule`
  resolves the molecule's identifiers (registry keys preferred over
  names) and emits one bibitem per cited source. Zero grammar
  changes — `@cite` rides the property-annotation form by design.

### Fixed
- Molecule annotations now canonicalise with spaces between them
  (`@name("Water") @cas("...")`), matching the TypeScript and Python
  canonicalisers; Ruby was the outlier joining them without a
  separator.

## [0.25.0] - 2026-09-14

### Added
- CLI `cite` — resolve a substance and emit the dataset-type Relaton
  bibitem XML (the citation track's user-facing entry point).
- Cross-engine parsing benchmarks (`benchmarks/engines.rb`,
  README with Ruby/TS/Python numbers) and the parsanol investigation
  verdict (compat shim ~6x slower than parslet; not adopted).

## [0.24.0] - 2026-09-13

### Added
- `AsciiChem::Citation` (TODO.impl 44): one dataset-type Relaton
  bibitem per (substance, source) — the citation track's core
  contract. Source-specific fields live in per-source profiles
  (PubChem, Common Chemistry); every identifier rides along as a
  keyword so citations are machine-checkable. Runtime dependency:
  relaton-bib (classic model).
- `Resolver::CommonChemistry` (TODO.impl 40, maintainer sign-off
  2026-09-13): CAS RN lookups against CAS Common Chemistry. CC BY-NC
  4.0 posture is enforced in code — the adapter never self-registers;
  users opt in explicitly, and every result carries the required
  attribution.

## [0.23.0] - 2026-09-12

### Added
- `AsciiChem::Resolver` — multi-source identifier resolution (TODO.impl
  38): opt-in adapter registry, one substance per source with
  provenance, cross-check Conflict on InChIKey disagreement, TTL
  cache in the user cache dir.
- `Resolver::PubChem` — keyless PUG-REST adapter with recorded
  offline fixtures; CAS via the name namespace (TODO.impl 39).
- CLI `resolve` (networked, cached, `--refresh`) and offline
  `validate` for identifier annotations (TODO.impl 41).

## [0.22.0] - 2026-09-12

### Added
- CLI `--from asciichem|smiles|molfile` on `convert`, plus
  `model-json`, `smiles`, `molfile`, and `structural-svg` output
  targets (TODO.impl 60).

### Changed
- Conformance validation uses schemas vendored in `spec/schemas`
  (json_schemer dev dependency); the asciichem-model rubygem
  dependency is removed — the contract repository is no longer
  distributed as a gem (TODO.impl 59).

## [0.21.0] - 2026-09-12

### Added
- Structure interchange (TODO.v2 09, TODO.impl 57): SMILES and
  molfile (CTfile V2000) ingestion and emission as modules of the one
  semantic model — `AsciiChem.parse_smiles` / `parse_molfile`,
  `to_smiles` / `to_molfile`. Ingested molecules are ordinary
  `Model::Molecule`s: graphs linearise into atoms + bond tokens +
  ring-closure digits (`Structure::Linearizer`), so every existing
  renderer, linter, and wire form works unchanged. The SMILES writer
  is deterministic (DFS, single-bond continuations, order-independent
  tie-breaks); aspirin and naphthalene round-trip exactly. v1
  deferrals, each with an actionable `ParseError`: chirality `@`/`@@`,
  E/Z directions `/` `\`, wildcard atoms, bonded ring closures.
- `Model::Atom#aromatic` / `#hydrogens` and an `aromatic` bond kind
  (asciichem-model 0.4.0 fields): lowercase SMILES atoms, bracket
  H-counts, molfile type-4 bonds (aromatic atoms marked from bonds).
- `AsciiChem::Structure` — shared graph walk + adjacency linearizer
  for the interchange formats; `StructuralSvg` renders aromatic bonds
  dashed; wire form carries the new fields both ways.
- Corpus levels: asciichem-tests v0.3.0 `structure/smiles/*` and
  `structure/molfile/*` fixtures at 100% (37 + 6 cases).

## [0.20.0] - 2026-09-12

### Added
- Canonical JSON wire form (`to_model_json` / `AsciiChem.from_model_json`)
  per asciichem-model v1: `AsciiChem::Wire` (lutaml-model Serializable
  classes, json mappings only - no hand-rolled serialization) bridged by
  `AsciiChem::WireAdapter` (model-to-model conversion, same pattern as
  the CML ModelAdapter). Emission covers every node type; ingestion
  covers the lossless core set (beyond-formulas nodes are emission-only
  until their corpus round-trip acceptance lands).
- Conformance runner over the shared corpus (asciichem-tests): L0
  emission + schema validation, L1 Text round-trip, L3 CML round-trip,
  L4 linter diagnostics, plus the ParseError contract for rejects.
  Emits conformance.json; CI clones the corpus and publishes the report
  as an artifact. Current claim: L0 149/149, L1 16/16, L3 23/23, L4 6/6.

## [0.19.0] - 2026-09-09

### Added
- `AsciiChem::Identifiers` — offline format validators for chemical
  identifier conventions, self-registering like linter checks
  (`cas` with check digit, `inchi` with formula-layer analysis,
  `inchikey` 14-10-1 format, `smiles` structural sanity). Purely
  lexical; no network, no assignment checking.
- `IdentifierFormatCheck` (linter) — validates `@cas`/`@inchi`/
  `@inchikey`/`@smiles` annotation values against the registry;
  unknown conventions are skipped.
- `IdentifierConsistencyCheck` (linter) — cross-checks identifier
  values against the molecule they annotate: InChI formula-layer
  element counts vs molecule composition (error), SMILES element set
  vs molecule elements with implicit hydrogens tolerated (warning).
- `Model::Molecule#element_counts(with_coefficient:)` — public
  composition API; `#hill_formula` and `#formula_weight` now share it.

### Fixed
- RSpec suite aborted non-deterministically mid-run (randomly
  truncated example counts, e.g. 56–748 of 788): CLI commands call
  `Kernel#exit` even on success, and the cli specs' `run` helper did
  not trap `SystemExit`, so under random ordering an uncaught exit
  aborted the suite while reporting "0 failures". The helper now
  traps it; five consecutive full runs execute all 788 examples.
- Linter registry re-registration in specs now globs all check files
  instead of a hardcoded list (new checks no longer vanish from the
  suite after `Registry.reset`).

## [0.18.1] - 2026-07-21

### Changed
- Updated gemspec summary and description to mention all
  beyond-formulas constructs (crystals, spectra, calculations,
  Z-matrices, reaction mechanisms) and the native CML round-trip
  via chemicalml.
- Added `docs_uri` metadata pointing to the AsciiChem documentation
  site.

## [0.18.0] - 2026-07-21

### Changed
- Beyond-formulas body validation: MechanismBuilder, SpectrumBuilder,
  and CalculationBuilder now validate each body line at parse time.
  Malformed entries (missing `:` separator) raise `ParseError` with
  the offending line number and content, instead of being silently
  dropped.

## [0.17.0] - 2026-07-21

### Added
- `Atom::Point3` value object (Struct with `x`, `y`, `z`, `to_a`,
  `magnitude`).
- `Atom#cartesian` and `Atom#fractional` accessors return Point3
  bundling the flat coordinate fields. Backwards compatible: flat
  accessors (`x2`/`y2`/`z2`, `x_fract`/`y_fract`/`z_fract`) remain.

## [0.16.0] - 2026-07-21

### Added
- `Node#to_structural_svg` shortcut — invokes
  `Formatter::StructuralSvg` for 2D diagram output. For Crystal
  nodes, projects fractional coordinates onto the ab-plane with a
  unit cell outline; for molecules with bonds, uses elkrb for
  graph layout (existing behaviour); falls back to linear Svg
  otherwise.
- `Formatter::StructuralSvg#visit_crystal` — renders a Crystal as
  a 2D projection of fractional coordinates with unit cell outline.

## [0.15.0] - 2026-07-21

### Changed
- Parser error messages now report `line N, col M` for multi-line
  inputs instead of `char N`. The caret pointer is positioned on
  the relevant line. Single-line inputs continue to use the
  existing char-position format.

## [0.14.0] - 2026-07-21

### Added
- `lint -f json` CLI option — emits diagnostics as a JSON array for
  tooling integration (CI, editors, downstream scripts). Each
  entry has `severity`, `message`, and `node` fields.

## [0.13.0] - 2026-07-21

### Added
- `Molecule#formula_weight` — sum of `atomic_mass × count` across
  all atoms (recurses through groups and nested molecules). Returns
  nil if any element lacks atomic mass data. Examples:
  `parse("H_2O").nodes.first.formula_weight` returns `18.015`;
  `parse("C_6H_12O_6")` returns `180.156`.
- `PeriodicTable.atomic_mass(symbol)` — IUPAC 2021 standard atomic
  weights for ~50 common elements. Single source of truth for
  atomic mass data.

### Changed
- `PeriodicTable::Element` struct gains `atomic_mass` field (nil
  when unpopulated).

## [0.12.0] - 2026-07-21

### Added
- `Molecule#hill_formula` — Hill-system canonical formula (C first,
  then H, then others alphabetically). Useful for indexing and
  display. `parse("C_2H_6O").nodes.first.hill_formula` returns
  `"C2H6O"`; `parse("H_2SO_4")` returns `"H2O4S"`.

### Changed
- `Linter.run` sorts diagnostics by severity (errors first) then by
  message for stable UX output. Also deduplicates identical
  (message, node) pairs from different checks.
- `AsciiChem::Parser` caches `Grammar` and `Transform` instances at
  the class level instead of allocating per parse. Benchmark: ~15%
  throughput improvement on repeated parses.

## [0.11.0] - 2026-07-21

### Added
- **Native CML wire for ZMatrix, Calculation, Mechanism, and
  reaction conditions.** Completes the native-wire migration arc
  for all beyond-formulas constructs:
  - ZMatrix emits as `<molecule>` with `<zMatrix>` child carrying
    the text form (structural length/angle/torsion children are a
    future enhancement).
  - Calculation emits as `<molecule>` with `<propertyList>` of
    `<property>` children, each with a `<scalar>` carrying value
    and units.
  - Mechanism emits as `<reaction>` with `<mechanism>` child.
    Currently uses the text form via title attribute; structural
    step-by-step representation is a future enhancement.
  - Reaction conditions (`<=>[Fe][400C]`) now emit as native
    `<conditionList>` with `<scalar>` children for above/below,
    replacing the `aci:conditionsAbove`/`aci:conditionsBelow`
    attributes used in v0.10.0 and earlier.

### Changed
- `ConditionsExtensions.inject`: now a no-op when native
  `<conditionList>` is present (defensive fallback only).
- `ModelAdapter::FromCanonical`: reads native `<conditionList>`
  via `conditions_from_canonical`.

## [0.10.0] - 2026-07-21

### Added
- **Native CML wire for Spectrum.** Spectrum nodes now emit as a
  `<molecule>` containing a native `<spectrum>` child (with `format`
  and `condition` attributes) plus a `<peakList>` of `<peak>`
  elements. Each peak carries `xValue`, `yValue`, `yMultiplicity`,
  and `title` (assignment) attributes per the CML Schema 3 spec.

### Changed
- `ModelAdapter::ToCanonical`: new `spectrum_to_canonical` mapper
  wraps Spectrum in a Molecule wire object with spectrum child.
- `ModelAdapter::FromCanonical`: detects molecule-with-spectrum and
  rebuilds as Spectrum node.
- `Translator::NATIVELY_WIRED`: now includes Spectrum.

## [0.9.0] - 2026-07-21

### Added
- **Native CML wire for Crystal.** Crystal nodes now emit as a
  `<molecule>` containing a native `<crystal>` child (with `<scalar>`
  cells and `<symmetry spaceGroup=...>`) plus an `<atomArray>` with
  fractional coordinates. Other CML tools can now read AsciiChem
  crystal output directly without needing the aci: extension
  namespace. Round-trip preserves all fields. The legacy aci:
  text-carrier form is still accepted on parse for backwards
  compatibility.

### Changed
- `ModelAdapter::ToCanonical`: new `crystal_to_canonical` mapper
  wraps Crystal in a Molecule wire object.
- `ModelAdapter::FromCanonical`: detects molecule-with-crystal and
  rebuilds as Crystal node.
- `Extensions::TopLevel.collect`: accepts `skip_classes:` parameter
  to suppress the aci: text carrier for constructs with native wire.
- `Translator::NATIVELY_WIRED`: registry of construct classes that
  have been migrated to native wire (currently just Crystal).

## [0.8.0] - 2026-07-21

### Changed
- `chemicalml` dependency bumped from `~> 0.2.1` to `~> 0.3.0`.
  chemicalml 0.3.0 fixes the wire serialization gaps that blocked
  Phases 06-10, 15 (native CML wire for Crystal/Spectrum/ZMatrix/
  Mechanism/Calculation/conditions). Molecule wire now serializes
  `<crystal>`, `<spectrum>`, `<zMatrix>`, `<propertyList>` children;
  Reaction wire now serializes `<conditionList>`, `<spectatorList>`,
  `<mechanism>` children.

### Added
- `.github/workflows/release.yml` — manual-dispatch release workflow
  that pushes the gem to RubyGems. Triggered via `gh workflow run
  release.yml -f version=X.Y.Z` after the version-bump PR merges.
  Verifies the input version matches `lib/asciichem/version.rb`.

## [0.7.0] - 2026-07-21

### Added
- Implicit subscripts on Hydrogen: `H2` now parses as `H_2`, so
  users can write `H2O`, `CH4`, `NH3` without explicit underscores.
  Resolves the long-pending feature request without breaking
  SMILES-style ring closures on other elements (Hydrogen cannot
  form ring closures — only 1 bond — so bare digits after H are
  unambiguously subscripts).

### Changed
- Grammar: new `hydrogen_atom` rule placed before `plain_atom` in
  the unit dispatch. The `match('[a-z]').absent?` lookahead ensures
  `He`, `Ho`, etc. fall through to plain_atom unchanged.

## [0.6.0] - 2026-07-20

### Added
- `Model::OpaqueCml` node + `Cml::OpaqueExtensions` module: preserve
  unknown CML elements through round-trip as opaque blobs.
- `Linter::ChargeBalanceCheck`: validates charge conservation in
  reactions (parallel to BalanceCheck's atom conservation).
- `Linter::CrystalSanityCheck`, `ZMatrixReferenceCheck`,
  `SpectrumPeakCheck`: validate cell parameters, ZMatrix references,
  and spectrum peak data.
- `Molecule#atom_count`: total atom count recursing through groups
  and nested molecules with subscripts and multiplicities applied.
- `Model::Molecule::Property`, `Meta`, `Label`, `Formula` Structs
  replace Hash-with-magic-keys fields.
- `Model::Spectrum::Peak`, `Calculation::Property`, `Mechanism::Step`
  Structs replace Hash-with-magic-keys fields.
- Formatter visit methods for `Crystal`, `Spectrum`, `Calculation`,
  `ZMatrix`, `Mechanism`, `OpaqueCml` across MathML, HTML, LaTeX, SVG.
- CLI smoke coverage for beyond-formulas constructs.
- Fuzz corpus files 16-20 (crystal, spectrum, calculation, zmatrix,
  mechanism).
- Benchmark cases for beyond-formulas constructs.

### Changed
- `Cml::Extensions` split into `Extensions::AtomAttributes` and
  `Extensions::TopLevel` sub-modules; facade preserves public API.
- `Cml::MetadataExtensions` and `Cml::ConditionsExtensions` extracted
  from inline Translator code as parallel extension channels.
- `Cml::ID_PREFIXES` is the single source of truth for canonical ID
  prefixes (atom/bond/molecule/reaction/group).
- `Extensions.ensure_namespace(root)` shared helper replaces six
  duplicated `namespace_declared?` / `ensure_namespace` methods.
- `Model::Bond` owns `CML_ORDER_CODES`, `KIND_BY_CML_ORDER`,
  `CML_STEREO_CODES` (was duplicated across adapter directions).
- `Model::Group` owns `BRACKETS` with `{open, close, wire}` attrs.
- `Model::Reaction` owns `ARROW_BY_WIRE` inverse map.
- `Model::Crystal` owns `CELL_PARAMS`, `LENGTH_FIELDS`, `ANGLE_FIELDS`,
  `CELL_LABELS`, `#each_cell_param(format)` as single source for cell
  parameter labels across formatters.
- `Extensions::TopLevel::Handler.text_round_trip` and
  `.source_with_wrapper` factory methods eliminate duplicate lambdas
  across 8 handlers.
- `Transform::BuilderHelpers` shared module included by all 5 builder
  classes.
- `Linter::Base.register(:name)` pattern — adding a check is one new
  file + one autoload entry.

### Fixed
- Empty body braces (`crystal[x]{}`, `spectrum[nmr](){}`, etc.) now
  parse correctly for all 5 beyond-formulas constructs. Root cause:
  parslet represents zero-match `.repeat` as `[]` not `""`.
- Cascade step conditions (`A ->[c1] B ->[c2] C`) now survive CML
  round-trip. Previously the inline translator code only walked
  top-level reactions.

## [0.5.1] - 2026-07-16

### Added
- CML round-trip for all five beyond-formulas constructs via aci:
  namespace extension elements.

## [0.5.0] - 2026-07-16

### Added
- Phase 5: reaction mechanism syntax (`mechanism{step1: A -> B;
  spectator: Na+}`).

## [0.4.1] - 2026-07-16

### Added
- Phase 3: computational chemistry results (`calc(method/basis){...}`).
- Phase 4: Z-Matrix internal coordinates (`zmatrix{C1; H2 C1 1.09; ...}`).

## [0.4.0] - 2026-07-16

### Added
- Phase 1: crystallography syntax (`crystal[NaCl](a=...,sg=...){...}`).
- Phase 2: spectroscopy syntax (`spectrum[nmr](type=1H,...){...}`).

## [0.3.4] - 2026-07-16

### Added
- Spin multiplicity (`C@m(2)`), atom title (`C@t("alpha")`), and
  fractional coordinates (`C@f(0.5,0.5,0.5)`) syntax.

## [0.3.3] - 2026-07-16

### Fixed
- Property and metadata CML round-trip for chemicalml 0.2.1.

## [0.3.2] - 2026-07-16

### Added
- Reaction conditions CML round-trip via aci: attributes.

## [0.3.1] - 2026-07-16

### Changed
- Adapted to chemicalml 0.2.1 (wire classes ARE the model).

## [0.3.0] - 2026-07-15

### Added
- Full CML support via chemicalml gem.
- aci: extension namespace for fields CML doesn't natively carry.
- New syntax: spin multiplicity, atom titles, fractional coordinates,
  molecule annotations (`@name`, `@inchi`, `@meta`, `@formula`,
  `@label`, `@mw`, `@title`).
- Group preservation through CML round-trip via `<aci:group>`.
- ElectronConfiguration and EmbeddedMath top-level constructs via aci:.
- `parse-cml` CLI subcommand.

## [0.2.0] - 2026-07-14

### Added
- Layout module (MoleculeWalker / GraphBuilder / ResultExtractor)
  using elkrb for 2D structural SVG.
- StructuralSvg formatter with bond-kind renderer registry.
- Ring closures (SMILES-style): `C1-C-C-C-C-C1` is cyclohexane.

## [0.1.0] - 2026-07-10

### Added
- Initial gem scaffold: autoload tree, version, errors.
- Core model: `Formula`, `Atom`, `Molecule`, `Group`, `Bond`,
  `Reaction`, `ElectronConfiguration`, `EmbeddedMath`, `Text`.
- Parslet parser and transform for v1 constructs.
- Formatters: MathML, Text (round-trip), HTML, LaTeX, SVG.
- Thor-based CLI: `convert`, `roundtrip`, `lint`, `parse-cml`,
  `version`.
- Comprehensive RSpec suite with round-trip conformance.

[Unreleased]: https://github.com/asciichem/asciichem-ruby/compare/v0.26.0...HEAD
[0.26.0]: https://github.com/asciichem/asciichem-ruby/compare/v0.25.0...v0.26.0
[0.25.0]: https://github.com/asciichem/asciichem-ruby/compare/v0.24.0...v0.25.0
[0.24.0]: https://github.com/asciichem/asciichem-ruby/compare/v0.23.0...v0.24.0
[0.23.0]: https://github.com/asciichem/asciichem-ruby/compare/v0.22.0...v0.23.0
[0.22.0]: https://github.com/asciichem/asciichem-ruby/compare/v0.21.0...v0.22.0
[0.21.0]: https://github.com/asciichem/asciichem-ruby/compare/v0.20.0...v0.21.0
[0.20.0]: https://github.com/asciichem/asciichem-ruby/compare/v0.19.0...v0.20.0
[0.18.1]: https://github.com/asciichem/asciichem-ruby/compare/v0.18.0...v0.18.1
[0.18.0]: https://github.com/asciichem/asciichem-ruby/compare/v0.17.0...v0.18.0
[0.17.0]: https://github.com/asciichem/asciichem-ruby/compare/v0.16.0...v0.17.0
[0.16.0]: https://github.com/asciichem/asciichem-ruby/compare/v0.15.0...v0.16.0
[0.15.0]: https://github.com/asciichem/asciichem-ruby/compare/v0.14.0...v0.15.0
[0.14.0]: https://github.com/asciichem/asciichem-ruby/compare/v0.13.0...v0.14.0
[0.13.0]: https://github.com/asciichem/asciichem-ruby/compare/v0.12.0...v0.13.0
[0.12.0]: https://github.com/asciichem/asciichem-ruby/compare/v0.11.0...v0.12.0
[0.11.0]: https://github.com/asciichem/asciichem-ruby/compare/v0.10.0...v0.11.0
[0.10.0]: https://github.com/asciichem/asciichem-ruby/compare/v0.9.0...v0.10.0
[0.9.0]: https://github.com/asciichem/asciichem-ruby/compare/v0.8.0...v0.9.0
[0.8.0]: https://github.com/asciichem/asciichem-ruby/compare/v0.7.0...v0.8.0
[0.7.0]: https://github.com/asciichem/asciichem-ruby/compare/v0.6.0...v0.7.0
[0.6.0]: https://github.com/asciichem/asciichem-ruby/compare/v0.5.1...v0.6.0
[0.5.1]: https://github.com/asciichem/asciichem-ruby/compare/v0.5.0...v0.5.1
[0.5.0]: https://github.com/asciichem/asciichem-ruby/compare/v0.4.1...v0.5.0
[0.4.1]: https://github.com/asciichem/asciichem-ruby/compare/v0.4.0...v0.4.1
[0.4.0]: https://github.com/asciichem/asciichem-ruby/compare/v0.3.4...v0.4.0
[0.3.4]: https://github.com/asciichem/asciichem-ruby/compare/v0.3.3...v0.3.4
[0.3.3]: https://github.com/asciichem/asciichem-ruby/compare/v0.3.2...v0.3.3
[0.3.2]: https://github.com/asciichem/asciichem-ruby/compare/v0.3.1...v0.3.2
[0.3.1]: https://github.com/asciichem/asciichem-ruby/compare/v0.3.0...v0.3.1
[0.3.0]: https://github.com/asciichem/asciichem-ruby/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/asciichem/asciichem-ruby/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/asciichem/asciichem-ruby/releases/tag/v0.1.0
    ### Changed
- Embedded-math MathML now crosses through the mml gem (plurimath/mml)
  in both directions: Plurimath output is parsed into a typed
  Mml::V3 graph and re-serialized by the framework before grafting —
  replacing xpath surgery on the raw string. mml (~> 2.3) is now a
  direct dependency (previously transitive via plurimath).
- New spec contract: every emitted MathML (and every shared-corpus
  golden) parses back through Mml.parse — output is valid per the
  typed MathML contract model, not just well-formed XML.


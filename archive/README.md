# Archive

Source kept for provenance, not loaded or packaged.

- `grammar_rules.rb` — the pre-PARG parslet grammar rules (the previous
  DSL that `GrammarRules.included` applied to the parslet `Grammar`).
  Superseded by the PARG artifact engine: `lib/asciichem/engine/parg_engine.rb`
  reads the vendored `engine/parg/asciichem.json` artifact and
  `lib/asciichem/transform_rules.rb` is the transform side. Archived
  2026-12-23 (issue #273): the file had no references left and its
  `autoload :GrammarRules` was removed with it.

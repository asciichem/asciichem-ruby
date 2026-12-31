# Mutation test report

- Generated: 448 mutants (37 syntax-invalid skipped)
- Evaluated: 448
- Killed: 370 · Survived: 78 · Timeout: 0 · Error: 0 · No targets: 0
- **Mutation score: 82.6%** (killed / (killed + survived + timeout))
- Scope: lib/asciichem/parser.rb, lib/asciichem/transform_rules.rb, lib/asciichem/limits.rb, lib/asciichem/ring_bonds.rb, lib/asciichem/reaction_roles.rb, lib/asciichem/wire_adapter.rb, lib/asciichem/model/*.rb, lib/asciichem/formatter/text.rb, lib/asciichem/linter/*.rb
- Seed: 1 · limit: none · budget: 1800s · duration: 169.0s

## Per file

| File | Evaluated | Killed | Survived | Timeout | Score |
|---|---|---|---|---|---|
| `lib/asciichem/parser.rb` | 33 | 22 | 11 | 0 | 66.7% |
| `lib/asciichem/model/molecule.rb` | 25 | 18 | 7 | 0 | 72.0% |
| `lib/asciichem/linter/crystal_sanity_check.rb` | 22 | 16 | 6 | 0 | 72.7% |
| `lib/asciichem/linter/identifier_consistency_check.rb` | 16 | 12 | 4 | 0 | 75.0% |
| `lib/asciichem/transform_rules.rb` | 90 | 68 | 22 | 0 | 75.6% |
| `lib/asciichem/linter/zmatrix_reference_check.rb` | 21 | 16 | 5 | 0 | 76.2% |
| `lib/asciichem/linter/balance_check.rb` | 23 | 18 | 5 | 0 | 78.3% |
| `lib/asciichem/linter/charge_balance_check.rb` | 29 | 23 | 6 | 0 | 79.3% |
| `lib/asciichem/model/atom.rb` | 21 | 18 | 3 | 0 | 85.7% |
| `lib/asciichem/formatter/text.rb` | 60 | 52 | 8 | 0 | 86.7% |
| `lib/asciichem/limits.rb` | 15 | 14 | 1 | 0 | 93.3% |
| `lib/asciichem/linter/base.rb` | 1 | 1 | 0 | 0 | 100.0% |
| `lib/asciichem/linter/bracket_balance_check.rb` | 5 | 5 | 0 | 0 | 100.0% |
| `lib/asciichem/linter/diagnostic.rb` | 2 | 2 | 0 | 0 | 100.0% |
| `lib/asciichem/linter/element_validation_check.rb` | 2 | 2 | 0 | 0 | 100.0% |
| `lib/asciichem/linter/identifier_format_check.rb` | 3 | 3 | 0 | 0 | 100.0% |
| `lib/asciichem/linter/identity_cross_check.rb` | 8 | 8 | 0 | 0 | 100.0% |
| `lib/asciichem/linter/isotope_sanity_check.rb` | 8 | 8 | 0 | 0 | 100.0% |
| `lib/asciichem/linter/registry.rb` | 3 | 3 | 0 | 0 | 100.0% |
| `lib/asciichem/linter/spectrum_peak_check.rb` | 7 | 7 | 0 | 0 | 100.0% |
| `lib/asciichem/linter/unclosed_ring_check.rb` | 1 | 1 | 0 | 0 | 100.0% |
| `lib/asciichem/linter/valence_check.rb` | 4 | 4 | 0 | 0 | 100.0% |
| `lib/asciichem/model/bond.rb` | 2 | 2 | 0 | 0 | 100.0% |
| `lib/asciichem/model/calculation.rb` | 1 | 1 | 0 | 0 | 100.0% |
| `lib/asciichem/model/crystal.rb` | 2 | 2 | 0 | 0 | 100.0% |
| `lib/asciichem/model/electron_configuration.rb` | 2 | 2 | 0 | 0 | 100.0% |
| `lib/asciichem/model/identifier.rb` | 1 | 1 | 0 | 0 | 100.0% |
| `lib/asciichem/model/mechanism.rb` | 2 | 2 | 0 | 0 | 100.0% |
| `lib/asciichem/model/name.rb` | 1 | 1 | 0 | 0 | 100.0% |
| `lib/asciichem/model/node.rb` | 6 | 6 | 0 | 0 | 100.0% |
| `lib/asciichem/model/reaction.rb` | 8 | 8 | 0 | 0 | 100.0% |
| `lib/asciichem/model/spectrum.rb` | 1 | 1 | 0 | 0 | 100.0% |
| `lib/asciichem/model/zmatrix.rb` | 1 | 1 | 0 | 0 | 100.0% |
| `lib/asciichem/reaction_roles.rb` | 3 | 3 | 0 | 0 | 100.0% |
| `lib/asciichem/ring_bonds.rb` | 5 | 5 | 0 | 0 | 100.0% |
| `lib/asciichem/wire_adapter.rb` | 14 | 14 | 0 | 0 | 100.0% |

## Surviving mutants

- `lib/asciichem/formatter/text.rb:53` `if->unless` — `molecule.formulas.each { |f| parts << %(@formula("#{f.concise}")) if f.concise }`
- `lib/asciichem/formatter/text.rb:54` `if->unless` — `molecule.labels.each { |l| parts << %(@label("#{l.value}")) if l.value }`
- `lib/asciichem/formatter/text.rb:78` `&&->||` — `if atom.x2 && atom.y2`
- `lib/asciichem/formatter/text.rb:87` `&&->||` — `if atom.x_fract && atom.y_fract && atom.z_fract`
- `lib/asciichem/formatter/text.rb:87` `&&->||` — `if atom.x_fract && atom.y_fract && atom.z_fract`
- `lib/asciichem/formatter/text.rb:211` `if->unless` — `tokens << row.ref3 << row.dihedral if row.ref3`
- `lib/asciichem/formatter/text.rb:244` `<-><=` — `%(<!-- opaque: #{opaque.element_name} -->)`
- `lib/asciichem/formatter/text.rb:258` `unless->if` — `return arrow unless conds`
- `lib/asciichem/limits.rb:36` `>->>=` — `deepest = depth if depth > deepest`
- `lib/asciichem/linter/balance_check.rb:63` `1->0` — `{ node.element => (sub.zero? ? 1 : sub) * multiplier }`
- `lib/asciichem/linter/balance_check.rb:68` `1->0` — `mult = 1 if mult.zero?`
- `lib/asciichem/linter/balance_check.rb:91` `0->1` — `p = products.fetch(element, 0)`
- `lib/asciichem/linter/balance_check.rb:99` `0->1` — `r = reactants.fetch(element, 0)`
- `lib/asciichem/linter/balance_check.rb:100` `0->1` — `p = products.fetch(element, 0)`
- `lib/asciichem/linter/charge_balance_check.rb:33` `||->&&` — `return if reactants.nil? || products.nil?`
- `lib/asciichem/linter/charge_balance_check.rb:99` `||->&&` — `return 0 if charge.nil? || charge.to_s.empty?`
- `lib/asciichem/linter/charge_balance_check.rb:102` `<-><=` — `charge.to_s.match(/\A(?<sign>[+-])(?<n>\d*)\z/)`
- `lib/asciichem/linter/charge_balance_check.rb:102` `>->>=` — `charge.to_s.match(/\A(?<sign>[+-])(?<n>\d*)\z/)`
- `lib/asciichem/linter/charge_balance_check.rb:102` `>->>=` — `charge.to_s.match(/\A(?<sign>[+-])(?<n>\d*)\z/)`
- `lib/asciichem/linter/charge_balance_check.rb:103` `0->1` — `return 0 unless match`
- `lib/asciichem/linter/crystal_sanity_check.rb:15` `0->1` — `ANGLE_RANGE = (0.0..180.0)`
- `lib/asciichem/linter/crystal_sanity_check.rb:15` `0->1` — `ANGLE_RANGE = (0.0..180.0)`
- `lib/asciichem/linter/crystal_sanity_check.rb:15` `0->1` — `ANGLE_RANGE = (0.0..180.0)`
- `lib/asciichem/linter/crystal_sanity_check.rb:53` `false->true` — `num = Float(value, exception: false)`
- `lib/asciichem/linter/crystal_sanity_check.rb:77` `false->true` — `num = Float(value, exception: false)`
- `lib/asciichem/linter/crystal_sanity_check.rb:80` `<-><=` — `return if num >= 0 && num < 1`
- `lib/asciichem/linter/identifier_consistency_check.rb:56` `false->true` — `counts = molecule.element_counts(with_coefficient: false)`
- `lib/asciichem/linter/identifier_consistency_check.rb:87` `0->1` — `actual = molecule_counts.fetch(element, 0)`
- `lib/asciichem/linter/identifier_consistency_check.rb:88` `0->1` — `expected = inchi_counts.fetch(element, 0)`
- `lib/asciichem/linter/identifier_consistency_check.rb:96` `1->0` — `counts.sort.map { |element, count| count == 1 ? element : "#{element}#{count}" }.join`
- `lib/asciichem/linter/zmatrix_reference_check.rb:14` `0->1` — `ANGLE_RANGE = (0.0..180.0)`
- `lib/asciichem/linter/zmatrix_reference_check.rb:14` `0->1` — `ANGLE_RANGE = (0.0..180.0)`
- `lib/asciichem/linter/zmatrix_reference_check.rb:14` `0->1` — `ANGLE_RANGE = (0.0..180.0)`
- `lib/asciichem/linter/zmatrix_reference_check.rb:56` `false->true` — `value = Float(row.distance, exception: false)`
- `lib/asciichem/linter/zmatrix_reference_check.rb:78` `false->true` — `value = Float(row.dihedral, exception: false)`
- `lib/asciichem/model/atom.rb:46` `unless->if` — `return nil unless x2 || y2`
- `lib/asciichem/model/atom.rb:46` `||->&&` — `return nil unless x2 || y2`
- `lib/asciichem/model/atom.rb:138` `if->unless` — `parts << ring_closures.to_s if ring_closures`
- `lib/asciichem/model/molecule.rb:153` `if->unless` — `STEREO_TO_LETTER.fetch(stereo) if stereo`
- `lib/asciichem/model/molecule.rb:197` `&&->||` — `inner_mult = group_mult && group_mult.positive? ? group_mult : 1`
- `lib/asciichem/model/molecule.rb:197` `1->0` — `inner_mult = group_mult && group_mult.positive? ? group_mult : 1`
- `lib/asciichem/model/molecule.rb:201` `&&->||` — `inner_mult = coeff && coeff.positive? ? coeff : 1`
- `lib/asciichem/model/molecule.rb:201` `1->0` — `inner_mult = coeff && coeff.positive? ? coeff : 1`
- `lib/asciichem/model/molecule.rb:223` `0->1` — `0`
- `lib/asciichem/model/molecule.rb:229` `1->0` — `sub&.positive? ? sub : 1`
- `lib/asciichem/parser.rb:28` `0->1` — `char = pos ? pos[1].to_i : 0`
- `lib/asciichem/parser.rb:30` `0->1` — `snippet = line_text || text[[char - 10, 0].max, 20] || text`
- `lib/asciichem/parser.rb:30` `||->&&` — `snippet = line_text || text[[char - 10, 0].max, 20] || text`
- `lib/asciichem/parser.rb:31` `0->1` — `pointer_offset = char - (line_text ? char_for_line(text, line_no) : [char - 10, 0].max)`
- `lib/asciichem/parser.rb:47` `1->0` — `col_no = 1`
- `lib/asciichem/parser.rb:48` `0->1` — `current_line_start = 0`
- `lib/asciichem/parser.rb:66` `0->1` — `return 0 if line_no <= 1`
- `lib/asciichem/parser.rb:66` `<=-><` — `return 0 if line_no <= 1`
- `lib/asciichem/parser.rb:66` `1->0` — `return 0 if line_no <= 1`
- `lib/asciichem/parser.rb:68` `0->1` — `offset = 0`
- `lib/asciichem/parser.rb:83` `1->0` — `match ? match[1].strip : "valid AsciiChem syntax"`
- `lib/asciichem/transform_rules.rb:21` `&&->||` — `return nil if value.is_a?(Array) && value.empty?`
- `lib/asciichem/transform_rules.rb:474` `0->1` — `intensity: tokens[0],`
- `lib/asciichem/transform_rules.rb:475` `1->0` — `multiplicity: tokens[1],`
- `lib/asciichem/transform_rules.rb:555` `unless->if` — `return [] unless str`
- `lib/asciichem/transform_rules.rb:561` `if->unless` — `return nil if line.empty?`
- `lib/asciichem/transform_rules.rb:565` `0->1` — `atom: tokens[0],`
- `lib/asciichem/transform_rules.rb:566` `1->0` — `ref1: tokens[1],`
- `lib/asciichem/transform_rules.rb:612` `&&->||` — `unless kind&.strip == 'flow' && payload`
- `lib/asciichem/transform_rules.rb:620` `||->&&` — `if source.nil? || target.nil? || source.empty? || target.empty?`
- `lib/asciichem/transform_rules.rb:620` `||->&&` — `if source.nil? || target.nil? || source.empty? || target.empty?`
- `lib/asciichem/transform_rules.rb:639` `&&->||` — `next nil unless key && val`
- `lib/asciichem/transform_rules.rb:648` `if->unless` — `next if stripped.empty?`
- `lib/asciichem/transform_rules.rb:663` `&&->||` — `s.start_with?('"') && s.end_with?('"') ? s[1..-2] : s`
- `lib/asciichem/transform_rules.rb:886` `if->unless` — `return nil if charge || oxidation`
- `lib/asciichem/transform_rules.rb:886` `||->&&` — `return nil if charge || oxidation`
- `lib/asciichem/transform_rules.rb:896` `<-><=` — `s.match(/\A(?<sign>[+-])(?<n>\d*)\z/)`
- `lib/asciichem/transform_rules.rb:896` `>->>=` — `s.match(/\A(?<sign>[+-])(?<n>\d*)\z/)`
- `lib/asciichem/transform_rules.rb:896` `>->>=` — `s.match(/\A(?<sign>[+-])(?<n>\d*)\z/)`
- `lib/asciichem/transform_rules.rb:909` `1->0` — `match && match[1]`
- `lib/asciichem/transform_rules.rb:918` `1->0` — `s = s[1..] if marker && s.start_with?(marker)`
- `lib/asciichem/transform_rules.rb:967` `&&->||` — `text.is_a?(Array) && text.empty? ? nil : text&.to_s # empty bracket (#334)`
- `lib/asciichem/transform_rules.rb:1008` `&&->||` — `hash = data.is_a?(Array) ? data.find { |s| s.is_a?(Hash) && s.key?(:first) } : data`

## Timeouts / errors

None.

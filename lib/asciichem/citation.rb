# frozen_string_literal: true

# relaton 3.1 is the consolidated gem: its Relaton::Bib namespace
# carries the typed lutaml-model bibliography models.
require 'yeptris/json'
require 'relaton/bib'

module AsciiChem
  # Citation track (TODO.v2 08; TODO.impl 44): a bibitem is a function
  # of (substance, source) — one dataset-type Relaton bibitem per
  # source the user chooses to cite, because two databases agreeing on
  # a substance are still two different documents.
  #
  # Source-specific fields (link shape, publisher string, docidentifier
  # scheme) live in PROFILES; adding a source is one entry (OCP).
  module Citation
    # Source-specific citation profile. Default fields fall back to
    # the substance's provenance.
    Profile = Struct.new(:publisher, :link_for, :identifier_for, keyword_init: true)

    PROFILES = Global.freeze({
      'pubchem' => Profile.new(
        publisher: 'PubChem, U.S. National Library of Medicine',
        link_for: lambda do |substance|
          cid = substance.identifier_value('pubchem-cid')
          "https://pubchem.ncbi.nlm.nih.gov/compound/#{cid}" if cid
        end,
        identifier_for: lambda do |substance|
          cid = substance.identifier_value('pubchem-cid')
          "PubChem CID #{cid}" if cid
        end
      ),
      'common_chemistry' => Profile.new(
        publisher: 'CAS Common Chemistry',
        link_for: lambda do |substance|
          cas = substance.identifier_value('cas')
          "https://commonchemistry.cas.org/detail?cas_rn=#{cas}" if cas
        end,
        identifier_for: lambda do |substance|
          cas = substance.identifier_value('cas')
          "CAS RN #{cas}" if cas
        end
      ),
      'wikidata' => Profile.new(
        publisher: 'Wikidata, Wikimedia Foundation',
        link_for: lambda do |substance|
          qid = substance.identifier_value('wikidata-qid')
          "https://www.wikidata.org/wiki/#{qid}" if qid
        end,
        identifier_for: lambda do |substance|
          qid = substance.identifier_value('wikidata-qid')
          "Wikidata #{qid}" if qid
        end
      ),
      'chebi' => Profile.new(
        publisher: 'ChEBI, European Bioinformatics Institute (EMBL-EBI)',
        link_for: lambda do |substance|
          id = substance.identifier_value('chebi')
          "https://www.ebi.ac.uk/chebi/searchId.do?chebiId=#{id}" if id
        end,
        identifier_for: lambda do |substance|
          id = substance.identifier_value('chebi')
          "ChEBI #{id}" if id
        end
      ),
      'chembl' => Profile.new(
        publisher: 'ChEMBL, European Bioinformatics Institute (EMBL-EBI)',
        link_for: lambda do |substance|
          id = substance.identifier_value('chembl')
          "https://www.ebi.ac.uk/chembl/compound_report_card/#{id}/" if id
        end,
        identifier_for: lambda do |substance|
          id = substance.identifier_value('chembl')
          "ChEMBL #{id}" if id
        end
      )
    })

    DEFAULT_PROFILE = Global.freeze(Profile.new(
      publisher: nil,
      link_for: ->(_substance) {},
      identifier_for: lambda do |substance|
        key = substance.identifiers.first
        "#{key.convention}: #{key.value}" if key
      end
    ))
    private_constant :DEFAULT_PROFILE

    # The citation format writers (#349): Relaton XML (default), BibTeX,
    # CSL-JSON, and RIS.
    FORMATS = Global.freeze(%w[relaton bibtex csl ris])

    # LaTeX special-character escapes for BibTeX field values.
    BIBTEX_ESCAPES = Global.freeze({
      '\\' => '\textbackslash{}', '{' => '\{', '}' => '\}',
      '&' => '\&', '%' => '\%', '$' => '\$', '#' => '\#',
      '_' => '\_', '~' => '\textasciitilde{}', '^' => '\textasciicircum{}'
    })
    private_constant :BIBTEX_ESCAPES

    class << self
      # Builds a Relaton dataset-type bibitem for the substance as
      # cited from its recorded source. Raises when the substance
      # carries no provenance (hand-built, not resolved).
      def bibitem(substance)
        provenance = substance.provenance
        raise Error, 'substance has no provenance - resolve it first (AsciiChem::Resolver)' unless provenance&.source

        profile = PROFILES.fetch(provenance.source, DEFAULT_PROFILE)
        RelatonApi.dataset_bibitem(fields(substance, profile, provenance))
      end

      # Convenience: bibitem XML (what a document pipeline embeds).
      def to_xml(substance)
        RelatonApi.to_xml(bibitem(substance))
      end

      # The citation format writers (#349): Relaton XML (default), BibTeX,
      # CSL-JSON, and RIS. One citation per (substance, source).
      def write(substance, format = 'relaton')
        case format.to_s
        when 'relaton' then to_xml(substance)
        when 'bibtex' then to_bibtex(substance)
        when 'csl', 'csl-json', 'csl_json' then to_csl_json(substance)
        when 'ris' then to_ris(substance)
        else
          raise Error, "unknown citation format #{format.inspect} (formats: #{FORMATS.join(', ')})"
        end
      end

      # BibTeX @misc entry: deterministic key (InChIKey else
      # source:convention:value), title, year, howpublished = \url{link}
      # when the source has a link, and a note carrying the identifier,
      # source, retrieval date, and provenance attribution.
      def to_bibtex(substance)
        data = citation_data(substance)
        lines = ["@misc{#{data[:key]},"]
        lines << "  title = {#{bibtex_escape(data[:title])}},"
        lines << "  year = {#{data[:year]}},"
        lines << "  howpublished = {\\url{#{data[:link]}}}," if data[:link]
        lines << "  note = {#{bibtex_escape(data[:note])}}"
        lines << '}'
        lines.join("\n")
      end

      # CSL-JSON item (one object, compact, fixed key order).
      def to_csl_json(substance)
        data = citation_data(substance)
        item = {
          'id' => data[:key],
          'type' => 'dataset',
          'title' => data[:title],
          'publisher' => data[:publisher],
          'URL' => data[:link],
          'accessed' => { 'date-parts' => [data[:accessed_on].split('-').map(&:to_i)] },
          'note' => data[:note],
          'keyword' => data[:keywords].join(', ')
        }.compact
        Yeptris::JSON.dump(item)
      end

      # RIS record: TY DATA with TI/AU/PY/UR/N1/ID/KW fields and the
      # ER terminator.
      def to_ris(substance)
        data = citation_data(substance)
        lines = ['TY  - DATA',
                 "TI  - #{data[:title]}",
                 "AU  - #{data[:publisher]}",
                 "PY  - #{data[:year]}"]
        lines << "UR  - #{data[:link]}" if data[:link]
        lines << "N1  - #{data[:note]}"
        lines << "ID  - #{data[:key]}"
        data[:keywords].each { |keyword| lines << "KW  - #{keyword}" }
        lines << 'ER  - '
        lines.join("\n")
      end

      # The cite syntax (TODO.impl 45): a molecule annotated
      # `@cite("pubchem")` (a property annotation — the grammar needs
      # no extension) declares *which source to cite it from. This
      # resolves the molecule's identifiers and emits one bibitem per
      # cited source. Returns [[source, bibitem]] pairs; empty when the
      # molecule has no @cite annotations.
      #
      #   AsciiChem.parse('H_2O @name("water") @cite("pubchem")')
      #   AsciiChem::Citation.for_molecule(formula.nodes.first).map(&:last)
      #
      # `sources:` limits the citable set (an allow-list): cited
      # sources outside it are skipped — the document pipeline (the
      # metanorma plugin's `asciichem-sources` attribute) warns about
      # the exclusions; the gem stays silent and total.
      def for_molecule(molecule, cache: nil, fetch: nil, sources: nil)
        citable = citation_sources(molecule)
        citable &= Array(sources).map(&:to_s) if sources
        return [] if citable.empty?

        convention, value = lookup_key(molecule)
        unless value
          raise Error,
                'molecule carries no resolvable identifier for citation ' \
                '(annotate @cas/@inchikey/@smiles or @name)'
        end

        citable.filter_map do |source|
          substance = AsciiChem::Resolver[source].new.resolve(
            value: value, convention: convention, cache: cache, fetch: fetch
          )
          next unless substance

          [source, bibitem(substance)]
        end
      end

      private

      # The version-independent field payload: one hash describing the
      # citation, translated to Relaton objects by RelatonApi. The
      # provenance record travels as `notes` (Provenance#note_text).
      def fields(substance, profile, provenance)
        publisher = profile.publisher || provenance.source
        {
          type: 'dataset',
          title: "#{title_base(substance)} - #{publisher} substance record",
          docid: { id: profile.identifier_for.call(substance) || "#{provenance.source} substance",
                   type: provenance.source },
          publisher: publisher,
          accessed_on: accessed_on(provenance),
          link: profile.link_for.call(substance),
          keywords: substance.identifiers.map { |i| "#{i.convention}=#{i.value}" },
          notes: [provenance.note_text].compact
        }
      end

      # The property annotation whose title is "cite": values are the
      # source names to cite from.
      def citation_sources(molecule)
        molecule.properties
                .select { |p| p.title == 'cite' && p.value }
                .map(&:value)
      end

      # First identifier the resolver can look up by, in preference
      # order: unambiguous registry keys before names.
      def lookup_key(molecule)
        identifier = molecule.identifiers.find do |i|
          %w[cas inchikey pubchem-cid chebi chembl wikidata-qid].include?(i.convention)
        end
        return [identifier.convention, identifier.value] if identifier

        name = molecule.names.first
        return ['name', name.content] if name

        nil
      end

      def title_base(substance)
        substance.preferred_name || substance.identifier_value('cas') ||
          substance.identifier_value('inchikey') || 'Substance'
      end

      # The citation fields shared by the plain-text formats (BibTeX,
      # CSL-JSON, RIS): the Relaton fields plus the deterministic entry
      # key, year, and note text.
      def citation_data(substance)
        provenance = substance.provenance
        raise Error, 'substance has no provenance - resolve it first (AsciiChem::Resolver)' unless provenance&.source

        profile = PROFILES.fetch(provenance.source, DEFAULT_PROFILE)
        data = fields(substance, profile, provenance)
        {
          key: entry_key(substance, provenance),
          title: data[:title],
          publisher: data[:publisher],
          year: data[:accessed_on][0, 4],
          accessed_on: data[:accessed_on],
          link: data[:link],
          keywords: data[:keywords],
          note: note_text(data, provenance)
        }
      end

      # Deterministic entry key: the InChIKey when present, otherwise
      # source:convention:value of the first identifier, sanitized to
      # BibTeX-key-safe characters.
      def entry_key(substance, provenance)
        key = substance.identifier_value('inchikey')
        return key if key && !key.empty?

        first = substance.identifiers.first
        raw = if first
                "#{provenance.source}:#{first.convention}:#{first.value}"
              else
                provenance.source.to_s
              end
        raw.gsub(/[^A-Za-z0-9:._-]/, '_')
      end

      # The note: identifier, source, retrieval date, and the provenance
      # sentence (version + attribution) when it has content.
      def note_text(data, provenance)
        parts = [data[:docid][:id], "source: #{provenance.source}",
                 "retrieved: #{data[:accessed_on]}"]
        parts << provenance.note_text if provenance.note_text
        parts.compact.reject(&:empty?).join('; ')
      end

      def bibtex_escape(text)
        text.to_s.gsub(/[\\{}&%$#_~^]/) { |char| BIBTEX_ESCAPES.fetch(char) }
      end

      def accessed_on(provenance)
        return provenance.retrieved_at[0, 10] if provenance.retrieved_at

        Time.now.utc.strftime('%Y-%m-%d')
      end
    end

    # The relaton 3.1 API: Relaton::Bib::* typed models (lutaml-model).
    # Date's XML <on> element maps to the Ruby `at` attribute;
    # keywords carry their text in a nested vocab LocalizedString;
    # links are source Uri entries serializing to <uri type="src">.
    module RelatonApi
      module_function

      def dataset_bibitem(fields)
        Relaton::Bib::ItemData.new(
          type: fields[:type],
          title: [Relaton::Bib::Title.new(type: 'main', content: fields[:title])],
          docidentifier: [docidentifier(fields[:docid])],
          contributor: [contributor(fields[:publisher])],
          date: [Relaton::Bib::Date.new(type: 'accessed', at: fields[:accessed_on])],
          source: links(fields),
          keyword: fields[:keywords].map { |text| keyword(text) },
          note: notes(fields)
        )
      end

      def to_xml(item)
        item.to_xml
      end

      def links(fields)
        fields[:link] ? [Relaton::Bib::Uri.new(type: 'src', content: fields[:link])] : []
      end

      # The provenance record as a bibliographic note (TODO.v2 item 3):
      # retrieval source/version and the source's required attribution
      # — licence terms must survive into the document.
      def notes(fields)
        fields[:notes].map { |text| Relaton::Bib::Note.new(type: 'provenance', content: text) }
      end

      def docidentifier(docid)
        Relaton::Bib::Docidentifier.new(type: docid[:type], content: docid[:id])
      end

      def contributor(publisher)
        Relaton::Bib::Contributor.new(
          organization: Relaton::Bib::Organization.new(
            name: [Relaton::Bib::TypedLocalizedString.new(content: publisher)]
          ),
          role: [Relaton::Bib::Contributor::Role.new(type: 'publisher')]
        )
      end

      def keyword(text)
        Relaton::Bib::Keyword.new(
          vocab: Relaton::Bib::LocalizedString.new(content: text)
        )
      end
    end
    private_constant :RelatonApi
  end
end

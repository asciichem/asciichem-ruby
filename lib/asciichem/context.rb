# frozen_string_literal: true

module AsciiChem
  # Per-Ractor Context: the state that is NOT global read-only content.
  #
  # Memoised instances and caches belong to the Ractor that built
  # them — the PARG grammar and transform instances, the layout
  # backend, the resolver cache, the diagnostic short names. They
  # live in the current Ractor's local store: the main Ractor keeps
  # one store shared by its threads, each child Ractor its own. Class
  # and module instance variables are off-limits to non-main Ractors
  # (Ractor::IsolationError), so nothing memoised sits on a class.
  #
  # Context never crosses the Ractor boundary; a worker builds its
  # own. Read-only tables and the explicitly published values are the
  # other side — AsciiChem::Global.
  module Context
    module_function

    # Fetches (and memoises) +key+ in the current Ractor's store.
    def fetch(key)
      store = Ractor.current[:asciichem_context] ||= {}
      return store[key] if store.key?(key)

      store[key] = yield
    end

    # Sets +value+ under +key+ in the current Ractor's store — an
    # explicit configuration belongs to the Ractor that set it.
    def set(key, value)
      (Ractor.current[:asciichem_context] ||= {})[key] = value
    end

    # True on the main Ractor — the only one allowed to publish
    # global content.
    def main?
      Ractor.current == Ractor.main
    end
  end
end

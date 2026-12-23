# frozen_string_literal: true

module AsciiChem
  # Global READ-ONLY content: the values every Ractor may read.
  #
  # Ractor safety is a two-sided architecture:
  #
  # - **Global** (this module) — read-only content. Tables and
  #   registries defined at load time are deep-frozen through
  #   `Global.freeze` on the constant. The few values that must
  #   cross the boundary after load — the native grammar handle, the
  #   chemomer FFI binding modules, the resolver / identifier /
  #   linter registries — go through `Global.publish`, from the main
  #   Ractor only, and each publication states why it is safe to
  #   share.
  # - **Context** (AsciiChem::Context) — everything else: per-Ractor
  #   instances and caches. Context never flows through here.
  #
  # The store is copy-on-write and shareable: a worker reads the
  # frozen snapshot the main Ractor published, never a half-written
  # one, and a worker write raises.
  module Global
    module_function

    # Deep-freezes +value+ so worker Ractors may read it. A shallow
    # freeze is not enough: every object in the graph must be
    # shareable.
    def freeze(value)
      Ractor.make_shareable(value)
    end

    # Publishes +value+ under +key+ for every Ractor; returns the
    # value. Main Ractor only.
    def publish(key, value)
      raise Error, "AsciiChem global content is published from the main Ractor only" unless main?

      @store = freeze(store.merge(key => freeze(value)))
      value
    end

    # The published value under +key+, or nil when nothing was
    # published.
    def [](key)
      store[key]
    end

    # True on the main Ractor — the only one allowed to publish.
    def main?
      Ractor.current == Ractor.main
    end

    def store
      @store ||= freeze({})
    end
    private_class_method :store
  end
end

# frozen_string_literal: true

module AsciiChem
  module Inchi
    # Engine that drives the native chemomer engine (the Rust port)
    # through its C ABI. The library is a documented external
    # artifact — nothing is vendored: the precompiled chemomer gem
    # bundles the cdylib (`gem install chemomer`), or build it once
    # from the chemomer checkout (`cargo build --release`) and point
    # CHEMOMER_LIB at the cdylib, the same opt-in shape as the
    # BinaryEngine's ASCIICHEM_INCHI_BIN. The `ffi` gem loads lazily —
    # the core gem stays dependency-free.
    #
    #   AsciiChem::Inchi.engine = AsciiChem::Inchi::NativeEngine.new
    #   AsciiChem::Inchi.engine = AsciiChem::Inchi::NativeEngine.new(lib: "/path/libchemomer.dylib")
    class NativeEngine < Engine
      attr_reader :lib

      def initialize(lib: ChemomerLib.resolve)
        super()
        @lib = lib
        unless @lib
          raise AsciiChem::Error,
                'chemomer native engine: install the precompiled chemomer gem ' \
                '(gem install chemomer) or set CHEMOMER_LIB to a built cdylib ' \
                '(cargo build --release in the chemomer checkout)'
        end
        return if File.readable?(@lib)

        raise AsciiChem::Error, "chemomer native engine: #{@lib} is not readable"
      end

      # model → molfile → chemomer → Identity. The molfile emission is
      # the pipe, exactly as in the BinaryEngine.
      def identity(molecule)
        Inchi.reject_not_inchi_able!(molecule)
        identity_of_molfile(AsciiChem::Molfile.write(molecule))
      end

      # The molfile leg: chemomer reads the written bytes.
      def identity_of_molfile(molfile)
        inchi = call(molfile, :chemomer_from_molfile)
        inchikey = call(molfile, :chemomer_inchikey)
        Identity.new(inchi: inchi, inchikey: inchikey)
      end

      private

      def call(molfile, function)
        binding_class = self.class.binding_class(@lib)
        pointer = binding_class.public_send(function, molfile)
        # An FFI null return is a TRUTHY pointer object — `unless pointer`
        # never fires; nil?/null? is the only correct emptiness test.
        if pointer.nil? || pointer.null?
          message = binding_class.last_error
          raise AsciiChem::Error, "chemomer native engine: #{message || 'call failed'}"
        end
        value = pointer.read_string
        binding_class.chemomer_string_free(pointer)
        value
      end

      # One FFI module per library path — published global content:
      # attach_function defines the symbol bindings once and the
      # attached functions are stateless C entry points (the error
      # slot is thread-local), so one deep-frozen module serves every
      # Ractor. Built on the main Ractor; a worker that arrives first
      # gets the warm-up instruction instead of building one.
      def self.binding_class(path)
        Global[[:chemomer_binding, name, path]] || publish_binding_class(path)
      end

      def self.publish_binding_class(path)
        unless Context.main?
          raise AsciiChem::Error,
                'chemomer native engine: the binding must be initialised on the main Ractor first'
        end

        Global.publish([:chemomer_binding, name, path], build_binding_class(path))
      end
      private_class_method :publish_binding_class

      def self.build_binding_class(path)
        require 'ffi'
        Module.new do
          extend FFI::Library

          ffi_lib path
          attach_function :chemomer_from_molfile, %i[string], :pointer
          attach_function :chemomer_inchikey, %i[string], :pointer
          attach_function :chemomer_string_free, %i[pointer], :void
          attach_function :chemomer_last_error, [], :pointer

          def self.last_error
            pointer = chemomer_last_error
            pointer.null? ? nil : pointer.read_string
          end
        end
      end
      private_class_method :build_binding_class
    end
  end
end

# frozen_string_literal: true

module AsciiChem
  # Resolution of the chemomer engine cdylib for the NativeEngine
  # classes (Inchi and Rinchi): CHEMOMER_LIB when set, else the
  # precompiled chemomer gem's bundled engine — the platform gems carry
  # lib/chemomer/native/libchemomer.{so,dylib,dll}, so `gem install
  # chemomer` needs no Rust toolchain. nil when neither is present.
  module ChemomerLib
    module_function

    def resolve
      env = ENV.fetch('CHEMOMER_LIB', nil)
      return env if env

      bundled
    end

    # The chemomer gem's bundled cdylib; nil when the gem is absent or
    # is the source (ruby-platform) gem.
    def bundled
      require 'chemomer'
      Chemomer.bundled_lib
    rescue LoadError
      nil
    end
  end
end

# frozen_string_literal: true

require 'spec_helper'

RSpec.describe AsciiChem::ChemomerLib do
  around do |example|
    saved = ENV.fetch('CHEMOMER_LIB', nil)
    example.run
  ensure
    if saved.nil?
      ENV.delete('CHEMOMER_LIB')
    else
      ENV['CHEMOMER_LIB'] = saved
    end
  end

  describe '.resolve' do
    it 'prefers CHEMOMER_LIB when set' do
      ENV['CHEMOMER_LIB'] = '/opt/chemomer/libchemomer.so'
      expect(described_class.resolve).to eq('/opt/chemomer/libchemomer.so')
    end

    it "falls back to the precompiled chemomer gem's bundled cdylib" do
      ENV.delete('CHEMOMER_LIB')
      bundled = described_class.bundled
      if bundled.nil?
        expect(described_class.resolve).to be_nil
      else
        expect(described_class.resolve).to eq(bundled)
        expect(File.basename(bundled)).to start_with('libchemomer.')
      end
    end
  end
end

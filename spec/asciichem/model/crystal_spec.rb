# frozen_string_literal: true

require "spec_helper"

RSpec.describe AsciiChem::Model::Crystal do
  describe "#to_s" do
    it "includes the spacegroup parameter" do
      crystal = AsciiChem.parse("crystal[NaCl](a=5.64,sg=Fm-3m){Na@f(0,0,0)}").nodes.first
      expect(crystal.to_s).to eq("crystal[NaCl](a=5.64,sg=Fm-3m){Atom(Na)}")
    end

    it "omits the spacegroup parameter when absent" do
      crystal = AsciiChem.parse("crystal[NaCl](a=5.64){Na@f(0,0,0)}").nodes.first
      expect(crystal.to_s).to eq("crystal[NaCl](a=5.64){Atom(Na)}")
    end
  end
end

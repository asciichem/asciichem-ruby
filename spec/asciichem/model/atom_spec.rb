# frozen_string_literal: true

require "spec_helper"

RSpec.describe AsciiChem::Model::Atom do
  describe "#initialize" do
    it "sets the element" do
      atom = described_class.new(element: "C")
      expect(atom.element).to eq("C")
    end

    it "defaults optional fields to nil" do
      atom = described_class.new(element: "C")
      expect(atom.isotope).to be_nil
      expect(atom.subscript).to be_nil
      expect(atom.superscript).to be_nil
      expect(atom.charge).to be_nil
      expect(atom.oxidation_state).to be_nil
    end
  end

  describe "#==" do
    it "is equal when all fields match" do
      a = described_class.new(element: "C", isotope: "14")
      b = described_class.new(element: "C", isotope: "14")
      expect(a).to eq(b)
    end

    it "is unequal when any field differs" do
      a = described_class.new(element: "C", isotope: "14")
      b = described_class.new(element: "C", isotope: "12")
      expect(a).not_to eq(b)
    end

    it "is unequal to other classes" do
      atom = described_class.new(element: "C")
      other = AsciiChem::Model::Text.new(content: "C")
      expect(atom).not_to eq(other)
    end
  end

  describe "#subscript_count" do
    it "is 1 when there is no subscript" do
      expect(described_class.new(element: "H").subscript_count).to eq(1)
    end

    it "reads a bare digit subscript" do
      expect(described_class.new(element: "H", subscript: "12").subscript_count).to eq(12)
    end

    it "reads a braced digit subscript" do
      expect(described_class.new(element: "H", subscript: "{12}").subscript_count).to eq(12)
    end

    it "is nil for a variable or fractional subscript" do
      %w[{x} {2x} {0.95} {1-x}].each do |sub|
        expect(described_class.new(element: "Fe", subscript: sub).subscript_count).to be_nil
      end
    end
  end

  describe "visitor dispatch" do
    let(:visitor) do
      Struct.new(:visited, keyword_init: true).new(visited: nil).tap do |s|
        s.define_singleton_method(:visit_atom) { |a| self.visited = a }
      end
    end

    it "calls visit_atom" do
      atom = described_class.new(element: "C")
      atom.accept(visitor)
      expect(visitor.visited).to be(atom)
    end

    it "raises NotImplementedError when the visitor lacks the visit method" do
      atom = described_class.new(element: "C")
      expect { atom.accept(Object.new) }
        .to raise_error(NotImplementedError, /does not implement visit_atom/)
    end
  end

  describe "#to_s" do
    it "renders the subscript, superscript and aromatic markers" do
      expect(described_class.new(element: "H", subscript: "2").to_s).to eq("Atom(H_2)")
      expect(described_class.new(element: "Ca", superscript: "2+").to_s).to eq("Atom(Ca^2+)")
      expect(described_class.new(element: "C", aromatic: true).to_s).to eq("Atom(Caromatic)")
    end
  end

  describe "#eql?" do
    it "mirrors #==" do
      a = described_class.new(element: "C", isotope: "14")
      b = described_class.new(element: "C", isotope: "14")
      c = described_class.new(element: "C", isotope: "12")
      expect(a.eql?(b)).to be(true)
      expect(a.eql?(c)).to be(false)
    end
  end

  describe "#fractional" do
    it "builds a point from a partial fractional coordinate" do
      atom = described_class.new(element: "Na", x_fract: "0.5")
      point = atom.fractional
      expect(point.x).to eq("0.5")
      expect(point.y).to be_nil
    end

    it "is nil without any fractional coordinate" do
      expect(described_class.new(element: "Na").fractional).to be_nil
    end
  end

  describe "Point3" do
    it "computes the magnitude of a complete point" do
      expect(described_class::Point3.new(x: 3, y: 4, z: 0).magnitude).to eq(5.0)
    end

    it "returns nil when a coordinate is missing" do
      expect(described_class::Point3.new(x: 1, y: 2).magnitude).to be_nil
    end
  end
end

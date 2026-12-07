# frozen_string_literal: true

require "spec_helper"

RSpec.describe AsciiChem::Molfile::FlatParity do
  let(:scale) { 60.0 }

  def slot(degrees, scale)
    radians = degrees * Math::PI / 180.0
    [scale * Math.cos(radians), scale * Math.sin(radians)]
  end

  # The wedge on each ligand in turn, the others in the plane.
  def readings(slots)
    (0...slots.length).map do |target|
      lifts = (0...slots.length).map { |index| index == target ? :up : :plane }
      described_class.parity(slots, lifts)
    end
  end

  it "reads a three-ligand triangle the same whichever ligand carries the wedge" do
    expect(readings([slot(90, scale), slot(210, scale), slot(330, scale)])).to eq([2, 2, 2])
  end

  it "reads a four-ligand centre over its four drawn directions" do
    expect(readings([slot(90, scale), slot(210, scale), slot(330, scale), slot(270, scale)]))
      .to eq([2, 1, 1, 2])
  end

  it "flips the reading when the wedge becomes a hash" do
    slots = [slot(90, scale), slot(210, scale), slot(330, scale)]
    expect(described_class.parity(slots, %i[plane down plane])).to eq(1)
    expect(described_class.parity(slots, %i[plane up plane])).to eq(2)
  end

  it "reads a wiggly bond as the unknown parity" do
    slots = [slot(90, scale), slot(210, scale), slot(330, scale)]
    reading = described_class.parity(slots, %i[plane either plane])
    expect(reading).to eq(described_class::UNKNOWN)
  end

  it "refuses two in-plane ligands drawn in one straight line" do
    ligands = [[0.0, 1.0], [1.0, 0.0], [-1.0, 0.0]]
    expect(described_class.parity(ligands, %i[up plane plane])).to eq(described_class::UNDEFINED)
  end
end

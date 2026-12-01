# frozen_string_literal: true

require "spec_helper"

RSpec.describe BoxLite::SimpleBox do
  def fake_box(removal_error: nil)
    BoxLiteSpec::FakeBox.new(id: "b1", removals: [], removal_error: removal_error)
  end

  def with_client(box)
    allow(BoxLite).to receive(:client).and_return(BoxLiteSpec::FakeCreateClient.new(box: box))
  end

  it "yields a box and force-removes it on success" do
    box = fake_box
    with_client(box)

    result = described_class.open(image: "alpine", &:id)

    expect(result).to eq("b1")
    expect(box.removals).to eq([true])
  end

  it "removes the box when the block raises and propagates the error" do
    box = fake_box
    with_client(box)

    expect do
      described_class.open(image: "alpine") { raise "boom" }
    end.to raise_error(RuntimeError, "boom")

    expect(box.removals).to eq([true])
  end

  it "does not mask the block error when cleanup fails" do
    box = fake_box(removal_error: BoxLite::ConnectionError.new("offline"))
    with_client(box)
    allow(described_class).to receive(:warn)

    expect do
      described_class.open(image: "alpine") { raise "boom" }
    end.to raise_error(RuntimeError, "boom")

    expect(described_class).to have_received(:warn).with(/failed to remove box b1/)
  end

  it "raises a cleanup error when the block succeeded" do
    box = fake_box(removal_error: BoxLite::ConnectionError.new("offline"))
    with_client(box)
    allow(described_class).to receive(:warn)

    expect do
      described_class.open(image: "alpine") { :ok }
    end.to raise_error(BoxLite::ConnectionError, "offline")

    expect(described_class).to have_received(:warn)
  end

  it "returns an open box without a block and closes it explicitly" do
    box = fake_box
    with_client(box)

    simple = described_class.open(image: "alpine")

    expect(simple).not_to be_closed
    expect(box.removals).to be_empty

    simple.close
    simple.close

    expect(simple).to be_closed
    expect(box.removals).to eq([true])
  end

  it "delegates exec" do
    box = fake_box
    with_client(box)

    expect(described_class.new(image: "alpine").exec("echo", "hi")).to eq(%w[echo hi])
  end
end

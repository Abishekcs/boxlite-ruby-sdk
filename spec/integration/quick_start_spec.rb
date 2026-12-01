# frozen_string_literal: true

require "spec_helper"

# Runs against a real `boxlite serve`. Enable with:
#
#   BOXLITE_INTEGRATION=1 BOXLITE_REST_URL=http://127.0.0.1:8100 rspec spec/integration
RSpec.describe "BoxLite integration", :integration do
  before do
    skip "set BOXLITE_INTEGRATION=1 to run" unless ENV["BOXLITE_INTEGRATION"] == "1"
  end

  it "creates a box, runs a command and removes it" do
    box = BoxLite::SimpleBox.open(image: ENV.fetch("BOXLITE_TEST_IMAGE", "alpine:latest"))

    result = box.exec("sh", "-c", "printf 'hello'")

    expect(result.stdout).to eq("hello")
    expect(result.exit_code).to eq(0)
    expect(result).to be_success

    box.close
    expect { BoxLite.client.get_box(box.id) }.to raise_error(BoxLite::NotFoundError)
  end

  it "returns a non-zero exit code as a result" do
    BoxLite::SimpleBox.open(image: ENV.fetch("BOXLITE_TEST_IMAGE", "alpine:latest")) do |box|
      result = box.exec("sh", "-c", "exit 3")

      expect(result.exit_code).to eq(3)
      expect(result).not_to be_success
    end
  end

  it "streams stdout and stderr separately" do
    BoxLite::SimpleBox.open(image: ENV.fetch("BOXLITE_TEST_IMAGE", "alpine:latest")) do |box|
      chunks = []
      result = box.exec_stream("sh", "-c", "printf out; printf err >&2") { |chunk| chunks << chunk }

      expect(result.exit_code).to eq(0)
      expect(chunks.select(&:stdout?).map(&:data).join).to eq("out")
      expect(chunks.select(&:stderr?).map(&:data).join).to eq("err")
    end
  end
end

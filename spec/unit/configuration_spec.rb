# frozen_string_literal: true

require "spec_helper"

RSpec.describe BoxLite::Configuration do
  around do |example|
    saved = ENV.to_h.slice("BOXLITE_REST_URL", "BOXLITE_API_KEY")
    example.run
  ensure
    ENV.delete("BOXLITE_REST_URL")
    ENV.delete("BOXLITE_API_KEY")
    saved.each { |key, value| ENV[key] = value }
  end

  it "reads defaults from the environment" do
    ENV["BOXLITE_REST_URL"] = "http://env.example:9000"
    ENV["BOXLITE_API_KEY"] = "secret"

    config = described_class.new

    expect(config.url).to eq("http://env.example:9000")
    expect(config.api_key).to eq("secret")
  end

  it "falls back to localhost when the environment is empty" do
    expect(described_class.new.url).to eq(described_class::DEFAULT_URL)
  end

  it "rejects non-http URLs" do
    expect { described_class.new(url: "ftp://example.com") }.to raise_error(ArgumentError, /http/)
  end

  it "rejects a URL without a host" do
    expect { described_class.new(url: "http://") }.to raise_error(ArgumentError, /host/)
  end

  it "redacts the API key in inspect" do
    config = described_class.new(url: "http://example.com", api_key: "super-secret")

    expect(config.inspect).not_to include("super-secret")
    expect(config.inspect).to include("[REDACTED]")
  end

  it "copies options with #with" do
    original = described_class.new(url: "http://example.com", api_key: "one", path_prefix: "acme")
    copy = original.with(api_key: "two")

    expect(copy.api_key).to eq("two")
    expect(copy.url).to eq("http://example.com")
    expect(copy.path_prefix).to eq("acme")
    expect(original.api_key).to eq("one")
  end

  it "validates a URL assigned after construction" do
    config = described_class.new(url: "http://example.com")

    expect { config.url = "nope" }.to raise_error(ArgumentError)
  end
end

# frozen_string_literal: true

require "spec_helper"

RSpec.describe BoxLite::HTTP do
  subject(:http) { described_class.new(configuration(api_key: "key-123")) }

  let(:base) { "http://boxlite.test" }

  it "sends bearer auth and accepts JSON" do
    stub = stub_request(:get, "#{base}/v1/me")
           .with(headers: { "Authorization" => "Bearer key-123", "Accept" => "application/json" })
           .to_return(json_response({ "sub" => "u1" }))

    expect(http.get("/v1/me")).to eq({ "sub" => "u1" })
    expect(stub).to have_been_requested.once
  end

  it "omits auth when disabled" do
    stub = stub_request(:get, "#{base}/v1/config")
           .with { |request| !request.headers.key?("Authorization") }
           .to_return(json_response({ "version" => "1" }))

    expect(http.get("/v1/config", auth: false)).to eq({ "version" => "1" })
    expect(stub).to have_been_requested.once
  end

  it "maps a nested error envelope" do
    stub_request(:get, "#{base}/v1/boxes/x").to_return(
      json_response({ "error" => { "code" => "not_found", "message" => "no box", "request_id" => "req-1" } },
                    status: 404)
    )

    expect { http.get("/v1/boxes/x") }.to raise_error(BoxLite::NotFoundError) do |error|
      expect(error.code).to eq("not_found")
      expect(error.status).to eq(404)
      expect(error.request_id).to eq("req-1")
      expect(error.message).to eq("no box")
    end
  end

  it "maps a flat legacy error envelope" do
    stub_request(:post, "#{base}/v1/boxes").to_return(
      json_response({ "code" => "invalid", "message" => "bad body" }, status: 400)
    )

    expect { http.post("/v1/boxes", body: {}) }.to raise_error(BoxLite::APIError) do |error|
      expect(error.code).to eq("invalid")
      expect(error.message).to eq("bad body")
    end
  end

  {
    401 => BoxLite::AuthenticationError,
    403 => BoxLite::AuthenticationError,
    404 => BoxLite::NotFoundError,
    409 => BoxLite::ConflictError,
    408 => BoxLite::TimeoutError,
    500 => BoxLite::APIError
  }.each do |status, klass|
    it "maps HTTP #{status} to #{klass}" do
      stub_request(:get, "#{base}/v1/boxes/x").to_return(status: status, body: "")

      expect { http.get("/v1/boxes/x") }.to raise_error(klass)
    end
  end

  it "keeps a non-JSON error body out of the message" do
    stub_request(:get, "#{base}/v1/boxes/x").to_return(status: 502, body: "<html>bad gateway</html>")

    expect { http.get("/v1/boxes/x") }.to raise_error(BoxLite::APIError, /bad gateway/)
  end

  it "retries an idempotent GET after a connection reset" do
    stub_request(:get, "#{base}/v1/boxes")
      .to_raise(Errno::ECONNRESET)
      .then
      .to_return(json_response({ "boxes" => [] }))

    expect(http.get("/v1/boxes")).to eq({ "boxes" => [] })
  end

  it "never retries a POST" do
    stub = stub_request(:post, "#{base}/v1/boxes").to_raise(Errno::ECONNRESET)

    expect { http.post("/v1/boxes", body: {}) }.to raise_error(BoxLite::ConnectionError)
    expect(stub).to have_been_requested.once
  end

  it "maps an open timeout" do
    stub_request(:get, "#{base}/v1/boxes").to_timeout

    expect { http.get("/v1/boxes") }.to raise_error(BoxLite::TimeoutError)
  end

  it "sends an idempotency key" do
    stub = stub_request(:post, "#{base}/v1/boxes")
           .with(headers: { "Idempotency-Key" => "abc" })
           .to_return(json_response({ "box_id" => "b1" }))

    http.post("/v1/boxes", body: {}, idempotency_key: "abc")
    expect(stub).to have_been_requested.once
  end
end

# frozen_string_literal: true

require "spec_helper"

RSpec.describe BoxLite::Client do
  let(:base) { "http://boxlite.test" }

  describe "path prefix" do
    it "uses a configured prefix" do
      expect(client(path_prefix: "acme").path("boxes")).to eq("/v1/acme/boxes")
    end

    it "skips the segment when the prefix is empty" do
      expect(client(path_prefix: "").path("boxes")).to eq("/v1/boxes")
    end

    it "discovers path_prefix from /v1/me" do
      stub_request(:get, "#{base}/v1/me")
        .to_return(json_response({ "sub" => "u1", "path_prefix" => "acme" }))
      boxes = stub_request(:get, "#{base}/v1/acme/boxes")
              .to_return(json_response({ "boxes" => [] }))

      expect(client(api_key: "key").boxes).to eq([])
      expect(boxes).to have_been_requested.once
    end

    it "accepts the legacy prefix field" do
      stub_request(:get, "#{base}/v1/me")
        .to_return(json_response({ "sub" => "u1", "prefix" => "team-42" }))
      boxes = stub_request(:get, "#{base}/v1/team-42/boxes")
              .to_return(json_response({ "boxes" => [] }))

      client(api_key: "key").boxes
      expect(boxes).to have_been_requested.once
    end

    it "omits the segment when the server reports null" do
      stub_request(:get, "#{base}/v1/me")
        .to_return(json_response({ "sub" => "u1", "path_prefix" => nil }))
      boxes = stub_request(:get, "#{base}/v1/boxes")
              .to_return(json_response({ "boxes" => [] }))

      client(api_key: "key").boxes
      expect(boxes).to have_been_requested.once
    end

    it "does not call /v1/me without a credential" do
      boxes = stub_request(:get, "#{base}/v1/boxes")
              .to_return(json_response({ "boxes" => [] }))

      client.boxes
      expect(boxes).to have_been_requested.once
      expect(a_request(:get, "#{base}/v1/me")).not_to have_been_made
    end
  end

  describe "boxes" do
    it "creates a box with only the supplied options" do
      stub = stub_request(:post, "#{base}/v1/boxes")
             .with do |request|
               JSON.parse(request.body) == { "image" => "alpine", "cpus" => 2, "env" => { "A" => "1" } } &&
                 request.headers["Idempotency-Key"] == "create-1"
             end
             .to_return(json_response({ "box_id" => "b1", "status" => "configured" }))

      box = client.create_box(image: "alpine", cpus: 2, env: { "A" => "1" },
                              idempotency_key: "create-1")

      expect(box.id).to eq("b1")
      expect(box.status).to eq("configured")
      expect(stub).to have_been_requested.once
    end

    it "lists boxes" do
      stub_request(:get, "#{base}/v1/boxes").to_return(
        json_response({ "boxes" => [{ "box_id" => "b1" }, { "box_id" => "b2" }] })
      )

      expect(client.boxes.map(&:id)).to eq(%w[b1 b2])
    end

    it "gets one box" do
      stub_request(:get, "#{base}/v1/boxes/b1")
        .to_return(json_response({ "box_id" => "b1", "status" => "running" }))

      expect(client.get_box("b1").status).to eq("running")
    end

    it "starts and stops a box" do
      start = stub_request(:post, "#{base}/v1/boxes/b1/start")
              .to_return(json_response({ "box_id" => "b1", "status" => "running" }))
      stop = stub_request(:post, "#{base}/v1/boxes/b1/stop")
             .to_return(json_response({ "box_id" => "b1", "status" => "stopped" }))

      expect(client.start_box("b1").status).to eq("running")
      expect(client.stop_box("b1").status).to eq("stopped")
      expect(start).to have_been_requested.once
      expect(stop).to have_been_requested.once
    end

    it "forces removal with a query flag" do
      stub = stub_request(:delete, "#{base}/v1/boxes/b1?force=true").to_return(status: 204)

      client.remove_box("b1", force: true)
      expect(stub).to have_been_requested.once
    end
  end

  describe "websocket URLs" do
    it "converts http to ws and keeps the API path" do
      url = client(path_prefix: "acme").websocket_url("/v1/acme/boxes/b1/executions/e1/attach",
                                                      query: { "stdin" => "0" })

      expect(url).to eq("ws://boxlite.test/v1/acme/boxes/b1/executions/e1/attach?stdin=0")
    end

    it "converts https to wss" do
      url = client(url: "https://api.example.com", path_prefix: "acme")
            .websocket_url("/v1/acme/boxes/b1")

      expect(url).to eq("wss://api.example.com/v1/acme/boxes/b1")
    end
  end
end

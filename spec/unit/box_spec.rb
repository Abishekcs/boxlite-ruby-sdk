# frozen_string_literal: true

require "spec_helper"

RSpec.describe BoxLite::Box do
  let(:stdout_frame) { ["\x01hello"].pack("A*").b }
  let(:stderr_frame) { ["\x02oops"].pack("A*").b }
  let(:exit_frame) { JSON.generate({ "type" => "exit", "exit_code" => 0 }) }
  let(:close_event) { [:close, 1000, "done"] }

  def default_socket
    BoxLiteSpec::FakeSocket.new([
                                  [:message, JSON.generate({ "type" => "exit", "exit_code" => 0 })],
                                  close_event
                                ])
  end

  def build_client(socket: default_socket, execution_info: nil)
    BoxLiteSpec::FakeClient.new(socket: socket, execution_info: execution_info)
  end

  def build_box(client)
    described_class.new(client, { "box_id" => "b1", "status" => "running", "image" => "alpine" })
  end

  it "collects stdout, stderr and the exit code" do
    socket = BoxLiteSpec::FakeSocket.new([
                                           [:message, stdout_frame],
                                           [:message, stderr_frame],
                                           [:message, exit_frame],
                                           close_event
                                         ])
    box = build_box(build_client(socket: socket))

    result = box.exec("sh", "-c", "echo hello")

    expect(result.stdout).to eq("hello")
    expect(result.stderr).to eq("oops")
    expect(result.exit_code).to eq(0)
    expect(result).to be_success
    expect(socket).to be_closed
  end

  it "sends the documented exec body" do
    client = build_client
    box = build_box(client)

    box.exec("python", "-c", "print(1)", env: { "A" => "1" }, working_dir: "/tmp", timeout: 5)

    expect(client.started).to eq([["b1", {
                                   "command" => "python",
                                   "args" => ["-c", "print(1)"],
                                   "env" => { "A" => "1" },
                                   "working_dir" => "/tmp",
                                   "timeout_seconds" => 5
                                 }]])
  end

  it "attaches read-only by default" do
    client = build_client
    build_box(client).exec("true")

    expect(client.opened.first[:query]).to eq({ "stdin" => "0" })
    expect(client.opened.first[:path]).to eq("/v1/boxes/b1/executions/e1/attach")
  end

  it "returns a non-zero exit as a result" do
    socket = BoxLiteSpec::FakeSocket.new([
                                           [:message, JSON.generate({ "type" => "exit", "exit_code" => 3 })],
                                           close_event
                                         ])
    result = build_box(build_client(socket: socket)).exec("sh", "-c", "exit 3")

    expect(result.exit_code).to eq(3)
    expect(result).not_to be_success
  end

  it "raises ExecFailed from exec!" do
    socket = BoxLiteSpec::FakeSocket.new([
                                           [:message, JSON.generate({ "type" => "exit", "exit_code" => 3 })],
                                           close_event
                                         ])
    box = build_box(build_client(socket: socket))

    expect { box.exec!("false") }.to raise_error(BoxLite::ExecFailed) do |error|
      expect(error.result.exit_code).to eq(3)
    end
  end

  it "streams chunks in arrival order" do
    socket = BoxLiteSpec::FakeSocket.new([
                                           [:message, stdout_frame],
                                           [:message, stderr_frame],
                                           [:message, exit_frame],
                                           close_event
                                         ])
    chunks = []
    result = build_box(build_client(socket: socket)).exec_stream("run") { |chunk| chunks << chunk }

    expect(chunks.map(&:stream)).to eq(%i[stdout stderr])
    expect(chunks.map(&:data)).to eq(%w[hello oops])
    expect(result.exit_code).to eq(0)
  end

  it "sends stdin and closes it" do
    client = build_client
    box = build_box(client)

    box.exec("cat", stdin: "hi")

    expect(client.opened.first[:query]).to eq({ "stdin" => "1" })
    expect(client.socket.written).to eq([
                                          [:binary, "hi"],
                                          [:text, JSON.generate({ "type" => "stdin_eof" })]
                                        ])
  end

  it "falls back to execution status when the stream closes without an exit frame" do
    client = build_client(socket: BoxLiteSpec::FakeSocket.new([close_event]),
                          execution_info: { "status" => "completed", "exit_code" => 7 })
    result = build_box(client).exec("slow")

    expect(result.exit_code).to eq(7)
  end

  it "maps a timed-out execution from the status fallback" do
    client = build_client(socket: BoxLiteSpec::FakeSocket.new([close_event]),
                          execution_info: { "status" => "timed_out", "exit_code" => nil })

    expect { build_box(client).exec("slow") }.to raise_error(BoxLite::TimeoutError)
  end

  it "reports a dropped stream that never finished" do
    client = build_client(socket: BoxLiteSpec::FakeSocket.new([close_event]),
                          execution_info: { "status" => "running", "exit_code" => nil })

    expect { build_box(client).exec("slow") }.to raise_error(BoxLite::ConnectionError)
  end

  it "kills the execution and raises when the client deadline expires" do
    socket = BoxLiteSpec::FakeSocket.new([], error: BoxLite::TimeoutError.new("idle"))
    client = build_client(socket: socket)

    expect { build_box(client).exec("sleep", "100", timeout: 1) }
      .to raise_error(BoxLite::TimeoutError, /timed out after 1s/)
    expect(client.killed).to eq([%w[b1 e1]])
  end

  it "rejects an empty command" do
    expect { build_box(build_client).exec }.to raise_error(ArgumentError)
  end
end

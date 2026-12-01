# frozen_string_literal: true

if ENV["COVERAGE"]
  require "simplecov"
  require "simplecov-cobertura"

  SimpleCov.coverage_dir(ENV.fetch("COVERAGE_DIR", "coverage"))
  SimpleCov.formatter = SimpleCov::Formatter::CoberturaFormatter
  SimpleCov.start do
    skip "/spec/"
    cover "lib/**/*.rb"
  end
end

require "boxlite"
require "webmock/rspec"

Dir[File.join(__dir__, "support", "**", "*.rb")].each { |file| require file }

WebMock.disable_net_connect!(allow_localhost: true)

module SpecHelpers
  def configuration(**overrides)
    BoxLite::Configuration.new(url: "http://boxlite.test", api_key: nil, **overrides)
  end

  def client(**overrides)
    BoxLite::Client.new(configuration(**overrides))
  end

  def json_response(body, status: 200)
    { status: status, body: JSON.generate(body), headers: { "Content-Type" => "application/json" } }
  end
end

RSpec.configure do |config|
  config.include SpecHelpers

  config.before do
    BoxLite.reset!
    WebMock.reset!
  end

  config.expect_with :rspec do |expectations|
    expectations.include_chain_clauses_in_custom_matcher_descriptions = true
  end

  config.mock_with :rspec do |mocks|
    mocks.verify_partial_doubles = true
  end

  config.shared_context_metadata_behavior = :apply_to_host_groups
  config.disable_monkey_patching!
  config.order = :random
  Kernel.srand config.seed
end

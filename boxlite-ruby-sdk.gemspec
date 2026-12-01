# frozen_string_literal: true

require_relative "lib/boxlite/version"

Gem::Specification.new do |spec|
  spec.name = "boxlite-ruby-sdk"
  spec.version = BoxLite::VERSION
  spec.authors = ["Dorian Zheng"]
  spec.email = ["xingzhengde72@gmail.com"]

  spec.summary = "Ruby SDK for BoxLite"
  spec.description = "Create and control BoxLite sandboxes from Ruby over the REST API."
  spec.homepage = "https://github.com/boxlite-ai/boxlite"
  spec.license = "Apache-2.0"
  spec.required_ruby_version = ">= 3.3.0"

  source_code_uri = "https://github.com/Abishekcs/boxlite-ruby-sdk"
  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["source_code_uri"] = source_code_uri
  spec.metadata["changelog_uri"] = "#{source_code_uri}/blob/main/CHANGELOG.md"
  spec.metadata["rubygems_mfa_required"] = "true"

  spec.files = Dir.chdir(__dir__) do
    Dir["lib/**/*.rb", "sig/**/*.rbi", "README.md", "CHANGELOG.md", "LICENSE"]
  end
  spec.require_paths = ["lib"]

  spec.add_dependency "websocket-driver", "~> 0.8"
end

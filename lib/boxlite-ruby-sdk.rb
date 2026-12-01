# frozen_string_literal: true

# Bundler requires a gem by its name by default. The gem is published as
# `boxlite-ruby-sdk`, while the library loads as `boxlite`, so this shim keeps
# both entry points working.
require "boxlite"

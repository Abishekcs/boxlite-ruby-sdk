# frozen_string_literal: true

module BoxLite
  module Paths
    module_function

    def join(base, path)
      base = "" if base.nil? || base == "/"
      joined = "#{base.chomp("/")}/#{path.sub(%r{\A/}, "")}"
      joined.start_with?("/") ? joined : "/#{joined}"
    end
  end
end

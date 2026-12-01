# frozen_string_literal: true

require "boxlite"

BoxLite.configure(url: ENV.fetch("BOXLITE_REST_URL", "http://localhost:8100"),
                  api_key: ENV.fetch("BOXLITE_API_KEY", nil))

BoxLite::SimpleBox.open(image: "python:3.11-slim") do |box|
  result = box.exec("python", "-c", "print('hello from boxlite')")
  puts result.stdout
end

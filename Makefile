RUBY ?= ruby
BUNDLE ?= bundle

.PHONY: install test test-unit test-integration lint fmt coverage build clean

install:
	$(BUNDLE) install

test: test-unit

test-unit:
	$(BUNDLE) exec rspec --tag '~integration'

test-integration:
	@if [ "$$BOXLITE_INTEGRATION" != "1" ]; then \
		echo "Skipping integration tests (set BOXLITE_INTEGRATION=1 and BOXLITE_REST_URL)"; \
	else \
		$(BUNDLE) exec rspec --tag integration; \
	fi

lint:
	$(BUNDLE) exec rubocop

fmt:
	$(BUNDLE) exec rubocop -a

coverage:
	COVERAGE=1 COVERAGE_DIR=coverage $(BUNDLE) exec rspec --tag '~integration'

build:
	gem build boxlite-ruby-sdk.gemspec

clean:
	rm -f boxlite-ruby-sdk-*.gem
	rm -rf coverage

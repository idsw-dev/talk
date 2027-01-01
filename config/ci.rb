# Run using bin/ci

CI.run do
  step "Dependencies", "bundle check"

  step "Style: Ruby", "bin/rubocop"

  step "Security: Gem audit", "bin/bundler-audit"
  step "Security: Importmap vulnerability audit", "bin/importmap audit"
  step "Security: Brakeman code analysis", "bin/brakeman --quiet --no-pager --exit-on-warn --exit-on-error"
  step "Tests: Rails", "bin/rails db:test:prepare test"
  step "Tests: System", "bin/rails db:test:prepare test:system"
  step "Tests: Seeds", "env RAILS_ENV=test bin/rails db:seed:replant"

  # Attestation is separate. See docs/local-ci.md before posting a named-SHA status.
end

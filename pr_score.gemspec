# frozen_string_literal: true

require_relative "lib/pr_score/version"

Gem::Specification.new do |spec|
  spec.name = "pr_score"
  spec.version = PrScore::VERSION
  spec.authors = ["Elia Schito"]
  spec.summary = "Score commits and PRs for review complexity and message clarity"
  spec.description = "Computes an effective diff size that discounts noise, moved code and repeated " \
                     "mechanical edits, then scores review load per commit and per PR, plus deterministic " \
                     "commit message checks."
  spec.homepage = "https://github.com/nebulab/pr_score"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.2"

  spec.files = Dir["lib/**/*.rb", "exe/*", "README.md", "LICENSE.txt"]
  spec.bindir = "exe"
  spec.executables = ["pr_score"]
  spec.require_paths = ["lib"]
  spec.metadata["rubygems_mfa_required"] = "true"
end

# frozen_string_literal: true

module PrScore
  # All tunable thresholds and weights in one place.
  class Config
    attr_accessor :noise_patterns, :test_patterns, :test_line_weight, :moved_line_weight, :cluster_cost, :min_cluster_size,
                  :subject_max_length, :vague_subjects, :body_required_above,
                  :spread_weight, :other_commits_weight, :undone_work_below, :grades

    def initialize
      @noise_patterns = [
        /(\A|\/)(Gemfile|yarn|pnpm-lock|package-lock|composer|Cargo|poetry)\.lock\z/,
        /\.lock\z/,
        %r{(\A|/)db/(schema\.rb|structure\.sql)\z},
        /__snapshots__\//,
        /\.snap\z/,
        %r{(\A|/)vendor/},
        %r{(\A|/)node_modules/},
        /\.min\.(js|css)\z/,
        /\.svg\z/
      ]
      @test_patterns = [
        %r{(\A|/)(spec|test|tests|__tests__|cypress)/},
        %r{(\A|/)test_[^/]*\z},
        /[._](spec|test|cy)\.\w+\z/
      ]
      @test_line_weight = 0.5
      @moved_line_weight = 0.05
      @cluster_cost = 2
      @min_cluster_size = 3

      @subject_max_length = 72
      @vague_subjects = /\A(fix(es|ed)?|update[sd]?|wip|changes?|misc|stuff|tweaks?|cleanup|refactor|minor|tmp|temp|\.+)\s*[.!]*\z/i
      @body_required_above = 30

      @spread_weight = 0.15
      @other_commits_weight = 0.3
      # Suggest a squash when the final diff is smaller than this fraction of its commits.
      @undone_work_below = 0.5
      # Upper bounds (exclusive) of complexity for each grade.
      @grades = { trivial: 3, very_easy: 4.5, easy: 6, moderate: 9, hard: 12, very_hard: Float::INFINITY }
    end
  end

  class << self
    def config = (@config ||= Config.new)

    def configure = yield(config)

    def reset_config! = (@config = Config.new)
  end
end

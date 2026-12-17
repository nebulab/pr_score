# frozen_string_literal: true

module PrScore
  # Aggregates commit scores into a PR-level report.
  #
  # Complexity is the heaviest commit plus a fraction of the others: ten small atomic
  # commits are easier to review than one commit of the same total size, because the
  # reviewer can go through them one at a time.
  class Report
    attr_reader :commit_scores

    def initialize(commits, config: PrScore.config)
      @config = config
      @commit_scores = commits.map { CommitScore.new(_1, config: config) }
    end

    # Weights are summed in linear space and the log is applied once, so a single-commit
    # PR has the same complexity as its commit's load.
    def complexity
      weights = commit_scores.map(&:weight).sort.reverse
      return 0.0 if weights.empty?

      PrScore.load_for(weights.first + @config.other_commits_weight * weights.drop(1).sum)
    end

    def grade = @config.grades.find { |_, max| complexity < max }&.first

    def clarity_min = commit_scores.map(&:clarity).min || 1.0

    def clarity_avg
      return 1.0 if commit_scores.empty?

      (commit_scores.sum(&:clarity) / commit_scores.size).round(2)
    end

    def effective_size = commit_scores.sum(&:effective_size).round(2)

    def raw_lines = commit_scores.sum { _1.analysis.raw_lines }

    def suggestions
      list = []
      heaviest = commit_scores.max_by(&:load)
      if heaviest && heaviest.load >= @config.grades[:moderate]
        list << "#{heaviest.commit.short_sha} carries most of the review load (#{heaviest.load}); consider splitting it"
      end
      commit_scores.each do |cs|
        if cs.flags.include?(:mixed_mechanical)
          list << "#{cs.commit.short_sha} mixes mechanical edits with #{cs.analysis.novel_lines} novel lines; " \
                  "move the mechanical part to its own commit"
        end
        cs.message.issues.each { list << "#{cs.commit.short_sha}: #{_1.message}" }
      end
      list
    end

    def to_h
      {
        complexity: complexity,
        grade: grade,
        clarity: { min: clarity_min, avg: clarity_avg },
        effective_size: effective_size,
        raw_lines: raw_lines,
        commits: commit_scores.map(&:to_h),
        suggestions: suggestions
      }
    end
  end
end

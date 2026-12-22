# frozen_string_literal: true

require_relative "pr_score/version"
require_relative "pr_score/config"
require_relative "pr_score/diff_parser"
require_relative "pr_score/diff_analysis"
require_relative "pr_score/message_check"
require_relative "pr_score/diff_score"
require_relative "pr_score/commit"
require_relative "pr_score/report"
require_relative "pr_score/git"

# Scores a list of commits for review complexity and message clarity.
#
#   report = PrScore.score("main..HEAD", repo: "path/to/repo")
#   report.complexity # => 7.4
#   report.grade      # => :moderate
module PrScore
  def self.load_for(weight) = Math.log2(1 + weight).round(2)

  def self.score(revs, repo: Dir.pwd, config: self.config)
    Report.new(Git.load(revs, repo: repo), config: config)
  end
end

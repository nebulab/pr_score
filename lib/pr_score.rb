# frozen_string_literal: true

require_relative "pr_score/version"
require_relative "pr_score/config"
require_relative "pr_score/diff_parser"
require_relative "pr_score/diff_analysis"
require_relative "pr_score/message_check"
require_relative "pr_score/graded"
require_relative "pr_score/diff_score"
require_relative "pr_score/commit"
require_relative "pr_score/report"
require_relative "pr_score/git"
require_relative "pr_score/patches"

# Scores commits, and lists of commits such as a PR, for review complexity and message clarity.
#
#   PrScore.commit("abc123").load                  # => 5.4
#   PrScore.score("main..HEAD").complexity         # => 7.4
#   PrScore.score("main..HEAD").final_diff.load    # => 6.1
#
# Without a repository, build the same objects from your own data: see Commit and Report.
module PrScore
  def self.load_for(weight) = Math.log2(1 + weight).round(2)

  # A clarity, from 0 to 1, as text: "65%".
  def self.percent(clarity) = format("%g%%", (clarity * 100).round(2))

  # The score of one commit of a git repository.
  def self.commit(rev, repo: Dir.pwd, config: self.config)
    CommitScore.new(Git.load(rev, repo: repo).first, config: config)
  end

  # The score of a list of commits of a git repository. The block receives each commit score
  # as soon as it is ready.
  def self.score(revs, repo: Dir.pwd, title: nil, description: nil, config: self.config, &)
    Report.new(Git.stream(revs, repo: repo), final_diff: Git.final_diff(revs, repo: repo),
                                           title: title, description: description, config: config, &)
  end
end

# frozen_string_literal: true

module PrScore
  # A commit to score. Build it yourself, or load it with PrScore::Git or PrScore::Patches.
  # Without subject and body it is a change that has no message yet, and there is nothing to check.
  class Commit
    attr_reader :sha, :subject, :body, :diff

    def initialize(sha:, diff:, subject: nil, body: nil)
      @sha = sha
      @subject = subject
      @body = body
      @diff = diff
    end

    def parsed_diff = @parsed_diff ||= DiffParser.parse(diff)

    def short_sha = sha.to_s[0, 10]
  end

  # The score of a commit: its diff plus its message.
  class CommitScore < DiffScore
    attr_reader :commit

    def initialize(commit, config: PrScore.config)
      super(commit.parsed_diff, config: config)
      @commit = commit
    end

    def message = @message ||= MessageCheck.new(subject: commit.subject, body: commit.body,
                                                effective_size: effective_size, config: @config)

    def clarity = message.clarity

    def to_h = { sha: commit.sha, subject: commit.subject, **message.to_h, **super }
  end
end

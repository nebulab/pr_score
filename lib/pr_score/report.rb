# frozen_string_literal: true

module PrScore
  # The score of a list of commits, such as a PR.
  #
  # The final diff, title and description are optional plain text, so they can come from any
  # system. Each has its own score and none of them changes the complexity.
  #
  # The block receives each commit score as soon as it is ready. With a lazy list of commits,
  # that happens before the next commit is read.
  #
  # Complexity is the heaviest commit plus a fraction of the others: ten small atomic
  # commits are easier to review than one commit of the same total size, because the
  # reviewer can go through them one at a time.
  class Report
    attr_reader :commit_scores, :final_diff

    def initialize(commits, final_diff: nil, title: nil, description: nil, config: PrScore.config)
      @config = config
      @commit_scores = commits.map { |commit|
        CommitScore.new(commit, config: config).tap { yield _1 if block_given? }
      }.to_a
      @final_diff = DiffScore.new(DiffParser.parse(final_diff), config: config) if final_diff
      @title = title
      @description = description
    end

    # Checks on the title and description, or nil when neither is given.
    def message
      return unless @title || @description

      @message ||= MessageCheck.new(subject: @title, body: @description,
                                    effective_size: (final_diff || self).effective_size, config: @config)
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

    # NOTE: most checks are guesses from the shape of the diff. A repeated edit can be a rename, but
    # also boilerplate such as documentation comments. Say "looks like" and "could" for a guess, and
    # state plainly only what is certain, such as a length.
    def suggestions
      list = []
      heaviest = commit_scores.max_by(&:load)
      if heaviest && heaviest.load >= @config.grades[:moderate]
        list << "#{heaviest.commit.short_sha} looks heavy to review (load #{heaviest.load}); it could be worth splitting"
      end
      commit_scores.each do |cs|
        if cs.flags.include?(:mixed_mechanical)
          edit, count = cs.analysis.substitutions.first
          list << "#{cs.commit.short_sha} looks like it mixes a repeated edit (#{count}× #{edit}) with " \
                  "#{cs.analysis.new_lines} new lines; if the edit is mechanical, it could go in its own commit"
        end
        cs.message.issues.each { list << "#{cs.commit.short_sha}: #{_1.message}" }
      end
      if undone_work?
        list << "The commits add up to #{effective_size.round} effective lines but the final diff has " \
                "#{final_diff.effective_size.round}; some commits could be undoing others, and squashing them could help"
      end
      message&.issues&.each { list << "Title and description: #{_1.message}" }
      list
    end

    def to_h
      {
        complexity: complexity,
        grade: grade,
        clarity: { min: clarity_min, avg: clarity_avg },
        effective_size: effective_size,
        raw_lines: raw_lines,
        final_diff: final_diff&.to_h,
        message: message&.to_h,
        commits: commit_scores.map(&:to_h),
        suggestions: suggestions
      }
    end

    private

    def undone_work?
      return false unless final_diff && effective_size > @config.body_required_above

      final_diff.effective_size < effective_size * @config.undone_work_below
    end
  end
end

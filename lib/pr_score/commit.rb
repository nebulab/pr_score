# frozen_string_literal: true

module PrScore
  # A commit to score. Build it yourself, or load it from a repo with PrScore::Git.
  class Commit
    attr_reader :sha, :subject, :body, :diff

    def initialize(sha:, subject:, diff:, body: "")
      @sha = sha
      @subject = subject
      @body = body
      @diff = diff
    end

    def parsed_diff = @parsed_diff ||= DiffParser.parse(diff)

    def short_sha = sha.to_s[0, 10]
  end

  class CommitScore
    attr_reader :commit

    def initialize(commit, config: PrScore.config)
      @commit = commit
      @config = config
    end

    def analysis = @analysis ||= DiffAnalysis.new(commit.parsed_diff.lines, config: @config).call

    def message = @message ||= MessageCheck.new(subject: commit.subject, body: commit.body,
                                                effective_size: analysis.effective_size, config: @config)

    def effective_size = analysis.effective_size

    def clarity = message.clarity

    # Number of distinct directories (two levels deep) touched, ignoring noise files.
    def spread
      @spread ||= commit.parsed_diff.files
                        .reject { |f| @config.noise_patterns.any? { f.match?(_1) } }
                        .map { |f| File.dirname(f).split("/").first(2).join("/") }
                        .uniq.size
    end

    # Linear review effort: effective size scaled up by how many areas are touched.
    def weight
      @weight ||= effective_size * (1 + @config.spread_weight * [spread - 1, 0].max)
    end

    # Cognitive load: logarithmic in weight (the 500th line costs less than the 5th).
    def load = @load ||= PrScore.load_for(weight)

    def flags
      @flags ||= [].tap do |f|
        f << :mixed_mechanical if mixed_mechanical?
        f << :binary_files if commit.parsed_diff.binary_files.any?
        f << :mostly_noise if analysis.raw_lines.positive? && analysis.noise_lines > analysis.raw_lines * 0.8
      end
    end

    # A rename/replace cluster sitting next to a meaningful amount of hand-written change:
    # the classic "rename + sneaky fix" commit. Moves don't count (reordering is normal).
    def mixed_mechanical?
      subst = analysis.substituted_lines
      novel = analysis.novel_lines
      return false if subst.zero? || novel < 10

      subst.fdiv(subst + novel).between?(0.3, 0.95)
    end

    def to_h
      {
        sha: commit.sha,
        subject: commit.subject,
        load: load,
        weight: weight.round(2),
        clarity: clarity,
        effective_size: effective_size,
        spread: spread,
        lines: {
          raw: analysis.raw_lines,
          noise: analysis.noise_lines,
          moved: analysis.moved_lines,
          substituted: analysis.substituted_lines,
          repeated: analysis.repeated_lines,
          novel: analysis.novel_lines
        },
        substitutions: analysis.substitutions,
        compression_ratio: analysis.compression_ratio,
        message_issues: message.issues.map { { code: _1.code, message: _1.message } },
        flags: flags
      }
    end
  end
end

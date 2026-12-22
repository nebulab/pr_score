# frozen_string_literal: true

module PrScore
  # Writes how each score is calculated, with the real numbers in the formulas.
  class Debug
    def initialize(io, config: PrScore.config)
      @io = io
      @config = config
    end

    def commit(score)
      @io.puts "#{score.commit.short_sha} #{score.commit.subject}".rstrip
      diff(score)
      message(score.message)
    end

    def report(report)
      if report.final_diff
        @io.puts "final diff"
        diff(report.final_diff)
      end
      if report.message
        @io.puts "title and description"
        message(report.message)
      end
      total(report)
    end

    private

    def diff(score)
      a = score.analysis
      blank = a.raw_lines - a.noise_lines - a.mechanical_lines - a.novel_lines
      line "lines", a.raw_lines, "#{a.noise_lines} noise + #{a.moved_lines} moved + #{a.substituted_lines} substituted + " \
                                 "#{a.repeated_lines} repeated + #{a.novel_lines} novel + #{blank} blank"
      line "effective", a.effective_size, "#{a.novel_lines} novel + " \
                                          "#{@config.moved_line_weight} × #{a.moved_lines + a.repeated_lines} moved or repeated + " \
                                          "#{@config.cluster_cost} × #{a.substitutions.size} distinct edits"
      line "weight", score.weight.round(2), "#{a.effective_size} × " \
                                            "(1 + #{@config.spread_weight} × #{[score.spread - 1, 0].max} extra directories)"
      line "load", score.load, "log2(1 + #{score.weight.round(2)})"
    end

    def message(check)
      line "clarity", check.clarity, ["1", *check.issues.map { "#{_1.weight} #{_1.code}" }].join(" - ")
    end

    def total(report)
      heaviest, *others = report.commit_scores.map(&:weight).sort.reverse
      @io.puts "total"
      line "complexity", report.complexity, "log2(1 + #{heaviest.to_f.round(2)} heaviest commit + " \
                                            "#{@config.other_commits_weight} × #{others.sum.to_f.round(2)} other commits)"
    end

    def line(name, value, formula) = @io.puts(format("  %-10s %s = %s", name, value, formula))
  end
end

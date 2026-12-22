# frozen_string_literal: true

module PrScore
  # Writes how each score is calculated. Each level adds to the one before:
  #
  #   1. the formulas, with the real numbers
  #   2. what is behind the numbers: the most repeated lines, the files, the directories
  #   3. every changed line, with the count it is in
  class Explainer
    MAX_EXAMPLES = 5
    MAX_WIDTH = 60

    def initialize(io, level: 1, config: PrScore.config)
      @io = io
      @level = level
      @config = config
    end

    def commit(score)
      @io.puts "#{score.commit.short_sha} #{score.commit.subject}".rstrip
      diff(score)
      message(score.message)
      lines(score) if @level >= 3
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
      line "lines", a.raw_lines, "#{a.noise_lines} noise + #{a.moved_lines} moved + #{a.substituted_lines} substituted + " \
                                 "#{a.repeated_lines} repeated + #{a.test_lines} test + #{a.novel_lines} novel + #{a.blank_lines} blank"
      line "effective", a.effective_size, "#{a.novel_lines} novel + " \
                                          "#{@config.test_line_weight} × #{a.test_lines} test + " \
                                          "#{@config.moved_line_weight} × #{a.moved_lines} moved + " \
                                          "#{@config.moved_line_weight} × #{a.repeated_lines} repeated + " \
                                          "#{@config.cluster_cost} × #{a.substitutions.size} distinct edits"
      details(score) if @level >= 2
      line "weight", score.weight.round(2), "#{a.effective_size} × " \
                                            "(1 + #{@config.spread_weight} × #{[score.spread - 1, 0].max} extra directories)"
      line "complexity", score.complexity, "log2(1 + #{score.weight.round(2)})"
    end

    def details(score)
      buckets = score.analysis.buckets
      examples "moved", buckets[:moved].select { _1.sign == :add }.map { _1.text.strip }.tally
      examples "edits", score.analysis.substitutions
      examples "repeated", buckets[:repeated].map { _1.text.strip }.tally
      examples "test", buckets[:test].map(&:file).tally
      examples "novel", buckets[:novel].map(&:file).tally
      @io.puts "             directories: #{score.directories.join(", ")}" if score.directories.any?
    end

    def examples(name, counts)
      return if counts.empty?

      shown = counts.sort_by { |_, n| -n }.first(MAX_EXAMPLES).map { |text, n| "#{n}× #{shorten(text)}" }
      shown << "#{counts.size - MAX_EXAMPLES} more" if counts.size > MAX_EXAMPLES
      @io.puts "             #{name}: #{shown.join(", ")}"
    end

    def shorten(text) = text.size > MAX_WIDTH ? "#{text[0, MAX_WIDTH - 1]}…" : text

    def lines(score)
      buckets = score.analysis.buckets
      bucket_of = {}.compare_by_identity
      buckets.each { |name, lines| lines.each { bucket_of[_1] = name } }

      score.parsed_diff.lines.group_by(&:file).each do |file, lines|
        @io.puts "  #{file}"
        noise, relevant = lines.partition { bucket_of[_1] == :noise }
        @io.puts "    noise        #{noise.size} lines" if noise.any?
        relevant.each do |line|
          next if bucket_of[line] == :blank

          @io.puts format("    %-11s  %s %s", bucket_of[line], line.sign == :add ? "+" : "-", line.text)
        end
      end
    end

    def message(check)
      penalties = check.issues.map { "#{PrScore.percent(_1.weight)} #{_1.code}" }
      line "clarity", PrScore.percent(check.clarity), ["100%", *penalties].join(" - ")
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

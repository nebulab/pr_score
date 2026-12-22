# frozen_string_literal: true

require "json"
require "optparse"

module PrScore
  class CLI
    Error = Class.new(StandardError)

    def initialize(argv, stdin: $stdin, out: $stdout, err: $stderr)
      @argv = argv.dup
      @stdin = stdin
      @out = out
      @err = err
      @options = { repo: Dir.pwd, format: :text, title: nil, description: nil, max_complexity: nil, min_clarity: nil }
    end

    def run
      revs = parser.parse(@argv)
      revs = ["#{default_base}..HEAD"] if revs.empty?
      report = revs == ["-"] ? score_stdin : score_revs(revs)

      case @options[:format]
      when :json then @out.puts JSON.pretty_generate(report.to_h)
      when :lint then report.suggestions.each { @out.puts _1 }
      else print_text(report)
      end
      exceeded = exceeded_thresholds(report)
      exceeded.each { @err.puts "pr_score: #{_1}" }

      exceeded.any? || (@options[:format] == :lint && report.suggestions.any?) ? 1 : 0
    rescue Error, Git::Error, OptionParser::ParseError => e
      @err.puts "pr_score: #{e.message}"
      2
    end

    private

    def score_revs(revs) = PrScore.score(revs, **@options.slice(:repo, :title, :description))

    def score_commits(commits) = Report.new(commits, **@options.slice(:title, :description))

    def score_stdin
      case text = String.new(@stdin.read, encoding: Encoding::UTF_8).scrub
      when /\A\s*\z/ then raise Error, "nothing to score on stdin"
      when /\A#{Patches::START}/ then score_commits(Patches.parse(text))
      when /\Adiff --git / then score_commits([Commit.new(sha: "diff", diff: text)])
      else score_revs(text.lines.filter_map { _1.split.first })
      end
    end

    def parser
      OptionParser.new do |o|
        o.banner = "Usage: pr_score [options] [REV... | BASE..HEAD | -]   (default: origin/HEAD..HEAD, or main..HEAD)"
        o.separator ""
        o.separator "With - it reads stdin: patches (git format-patch --stdout, gh pr diff --patch),"
        o.separator "a diff, or a list of commits, one per line (git log --oneline)."
        o.separator ""
        o.on("-C", "--repo PATH", "Repository path (default: current directory)") { @options[:repo] = _1 }
        o.on("--title TEXT", "Also check this PR title") { @options[:title] = _1 }
        o.on("--description TEXT", "Also check this PR description (needs --title)") { @options[:description] = _1 }
        o.on("--json", "Print the report as JSON") { @options[:format] = :json }
        o.on("--lint", "Print only the suggestions, and exit 1 if there are any") { @options[:format] = :lint }
        o.on("--max-complexity N", Float, "Exit 1 if PR complexity is above N") { @options[:max_complexity] = _1 }
        o.on("--min-clarity N", Float, "Exit 1 if any commit's clarity is below N (0..1)") { @options[:min_clarity] = _1 }
        o.on("-v", "--version") do
          @out.puts VERSION
          exit 0
        end
      end
    end

    def default_base
      %w[origin/HEAD main master].find do |b|
        Git.resolve(b, @options[:repo])
      rescue Git::Error
        false
      end || raise(Git::Error, "no main/master branch found; pass a range like base..HEAD")
    end

    def exceeded_thresholds(report)
      max, min = @options.values_at(:max_complexity, :min_clarity)
      [
        ("complexity #{report.complexity} is above #{max}" if max && report.complexity > max),
        ("clarity #{report.clarity_min} is below #{min}" if min && report.clarity_min < min)
      ].compact
    end

    def print_text(report)
      @out.puts "PR complexity: #{report.complexity} (#{report.grade})   " \
                "clarity: min #{report.clarity_min} / avg #{report.clarity_avg}   " \
                "effective lines: #{report.effective_size} of #{report.raw_lines} raw"
      if (final = report.final_diff)
        @out.puts "Final diff: load #{final.load}   effective lines: #{final.effective_size}"
      end
      @out.puts "Title and description: clarity #{report.message.clarity}" if report.message
      @out.puts
      report.commit_scores.each do |cs|
        a = cs.analysis
        @out.puts format("  %-10s load %5.2f  clarity %.2f  eff %6.1f  (novel %d, moved %d, subst %d, rep %d, noise %d)  %s",
                         cs.commit.short_sha, cs.load, cs.clarity, cs.effective_size,
                         a.novel_lines, a.moved_lines, a.substituted_lines, a.repeated_lines, a.noise_lines, cs.commit.subject)
        a.substitutions.first(3).each { |edit, n| @out.puts "               ↳ #{n}× #{edit}" }
      end
      return if report.suggestions.empty?

      @out.puts
      @out.puts "Suggestions:"
      report.suggestions.each { @out.puts "  - #{_1}" }
    end
  end
end

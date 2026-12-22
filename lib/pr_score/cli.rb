# frozen_string_literal: true

require "json"
require "optparse"
require_relative "explainer"

module PrScore
  class CLI
    Error = Class.new(StandardError)

    def initialize(argv, stdin: $stdin, out: $stdout, err: $stderr)
      @argv = argv.dup
      @stdin = stdin
      @out = out
      @err = err
      @options = { repo: Dir.pwd, format: :text, title: nil, description: nil, max_complexity: nil, min_clarity: nil, verbosity: 0 }
    end

    def run
      revs = parser.parse(@argv)
      return print_version if @options[:version]

      check_conflicts(revs)
      @explainer = Explainer.new(@err, level: @options[:verbosity]) if @options[:verbosity].positive?
      @options[:description] = read(@options[:description_file]) if @options[:description_file]
      revs = [range] if revs.empty?
      report = revs == ["-"] ? score_stdin : score_revs(revs)
      @explainer&.report(report)

      case @options[:format]
      when :json then @out.puts JSON.pretty_generate(report.to_h)
      when :lint then report.suggestions.each { @out.puts _1 }
      else print_text(report)
      end
      exceeded = exceeded_thresholds(report)
      exceeded.each { @err.puts "pr_score: #{_1}" }

      exceeded.any? || (@options[:format] == :lint && report.suggestions.any?) ? 1 : 0
    rescue Errno::EPIPE
      0 # the reader has what it needs, like `head -1`
    rescue Error, Git::Error, OptionParser::ParseError, SystemCallError => e
      @err.puts "pr_score: #{e.message}"
      2
    end

    private

    def print_version
      @out.puts VERSION
      0
    end

    def check_conflicts(revs)
      raise Error, "pass --base and --head, or a list of commits, not both" if revs.any? && @options.values_at(:base, :head).any?
      raise Error, "stdin can be the commits or the description, not both" if revs == ["-"] && @options[:description_file] == "-"
    end

    def range = "#{@options[:base] || default_base}..#{@options[:head] || "HEAD"}"

    def read(path) = String.new(path == "-" ? @stdin.read : File.read(path), encoding: Encoding::UTF_8).scrub

    def score_revs(revs) = PrScore.score(revs, **@options.slice(:repo, :title, :description), &explain_commit)

    def score_commits(commits) = Report.new(commits, **@options.slice(:title, :description), &explain_commit)

    def explain_commit = @explainer&.method(:commit)

    def score_stdin
      case text = read("-")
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
        o.on("--base REV", "Score the commits that are not in this branch") { @options[:base] = _1 }
        o.on("--head REV", "Score the commits of this branch (default: HEAD)") { @options[:head] = _1 }
        o.on("--title TEXT", "Also check this PR title") { @options[:title] = _1 }
        o.on("--description TEXT", "Also check this PR description") { @options[:description] = _1 }
        o.on("--description-file PATH", "Read the PR description from a file, or from stdin with -") do
          @options[:description_file] = _1
        end
        o.on("--json", "Print the report as JSON") { @options[:format] = :json }
        o.on("--lint", "Print only the suggestions, and exit 1 if there are any") { @options[:format] = :lint }
        o.on("-v", "--verbose", "Explain each score on stderr. Repeat it for more:",
             "  -v    the formulas, with the real numbers",
             "  -vv   the lines, files and directories behind the numbers",
             "  -vvv  every changed line, and how it is counted") { @options[:verbosity] += 1 }
        o.on("--max-complexity N", Float, "Exit 1 if PR complexity is above N") { @options[:max_complexity] = _1 }
        o.on("--min-clarity N", Float, "Exit 1 if any commit's clarity is below N, from 0 to 1 (0.8 is 80%)") { @options[:min_clarity] = _1 }
        o.on("-V", "--version", "Print the version") { @options[:version] = true }
        o.separator ""
        o.separator "How to read the scores:"
        o.separator "    complexity   effort to review a PR, a commit or a diff. Lower is better."
        o.separator "                 trivial below 3, very easy below 4.5, easy below 6, moderate below 9,"
        o.separator "                 hard below 12, very hard from there. From 9 it could be worth splitting"
        o.separator "    clarity      quality of the messages. Higher is better."
        o.separator "                 100% no problems, 80% or more small ones, below 80% it could be clearer"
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
        ("clarity #{PrScore.percent(report.clarity_min)} is below #{PrScore.percent(min)}" if min && report.clarity_min < min)
      ].compact
    end

    def print_text(report)
      @out.puts "PR complexity: #{report.rating}, good is below #{PrScore.config.grades[:easy]}   " \
                "message clarity: min #{PrScore.percent(report.clarity_min)}, average #{PrScore.percent(report.clarity_avg)}   " \
                "effective lines: #{report.effective_size} of #{report.raw_lines} raw"
      if (final = report.final_diff)
        @out.puts "Final diff: #{final.rating}   effective lines: #{final.effective_size}"
      end
      @out.puts "Title and description: clarity #{PrScore.percent(report.message.clarity)}" if report.message
      @out.puts
      report.commit_scores.each do |cs|
        a = cs.analysis
        @out.puts format("  %-10s %-17s  clarity %4s  eff %6.1f  (novel %d, test %d, moved %d, subst %d, rep %d, noise %d)  %s",
                         cs.commit.short_sha, cs.rating, PrScore.percent(cs.clarity), cs.effective_size,
                         a.novel_lines, a.test_lines, a.moved_lines, a.substituted_lines, a.repeated_lines, a.noise_lines, cs.commit.subject)
        a.substitutions.first(3).each { |edit, n| @out.puts "               ↳ #{n}× #{edit}" }
      end
      return if report.suggestions.empty?

      @out.puts
      @out.puts "Suggestions:"
      report.suggestions.each { @out.puts "  - #{_1}" }
    end
  end
end

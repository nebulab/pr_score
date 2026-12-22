# frozen_string_literal: true

require_relative "test_helper"
require "json"
require "stringio"

class GitCliTest < Minitest::Test
  include TestRepo

  def build_feature_branch(repo)
    repo.write("app/models/user.rb", (1..60).map { "  def m#{_1} = User.find_by(id: #{_1})" }.join("\n"))
    repo.commit("Add user model")
    repo.branch("feature")
    repo.write("app/models/user.rb", (1..60).map { "  def m#{_1} = User.find_by!(id: #{_1})" }.join("\n"))
    repo.commit("Raise on missing users")
    repo.write("app/services/billing.rb", (1..45).map { "rate_#{_1} = base * #{_1} / tax(#{_1 + 1})" }.join("\n"))
    repo.commit("wip")
  end

  def test_score_range_from_repo
    with_repo do |repo|
      build_feature_branch(repo)
      report = PrScore.score("main..feature", repo: repo.dir)

      assert_equal ["Raise on missing users", "wip"], report.commit_scores.map { _1.commit.subject }
      rename, wip = report.commit_scores
      assert_equal 0, rename.analysis.novel_lines
      assert_equal 45, wip.analysis.novel_lines
      assert_includes wip.message.issues.map(&:code), :vague_subject
      assert_includes wip.message.issues.map(&:code), :missing_body
    end
  end

  def test_individual_shas
    with_repo do |repo|
      repo.write("a.rb", "x = 1\n")
      sha = repo.commit("Add the first file")
      report = PrScore.score([sha], repo: repo.dir)
      assert_equal sha, report.commit_scores.first.commit.sha
    end
  end

  def test_cli_json_and_thresholds
    with_repo do |repo|
      build_feature_branch(repo)
      out = StringIO.new

      code = PrScore::CLI.new(["-C", repo.dir, "--json", "main..feature"], out: out).run
      assert_equal 0, code
      assert_equal 2, JSON.parse(out.string)["commits"].size

      err = StringIO.new
      assert_equal 1, PrScore::CLI.new(["-C", repo.dir, "--min-clarity", "0.8", "main..feature"], out: StringIO.new, err: err).run
      assert_equal "pr_score: clarity 25% is below 80%\n", err.string
      assert_equal 1, PrScore::CLI.new(["-C", repo.dir, "--max-complexity", "1", "main..feature"], out: StringIO.new).run
    end
  end

  def test_cli_text_defaults_to_main
    with_repo do |repo|
      build_feature_branch(repo)
      out = StringIO.new
      PrScore::CLI.new(["-C", repo.dir], out: out).run
      assert_match(/^PR complexity: Easy \(5\.54\), good is below 6   message clarity: min 25%, average 63%   effective lines: /, out.string)
      assert_match(/^  \h{10} Trivial \(1\.58\)     clarity 100%  eff    2\.0 .* Raise on missing users$/, out.string)
      assert_match(/^  \h{10} Easy \(5\.52\)        clarity  25%  eff   45\.0 .* wip$/, out.string)
      assert_match(/1\d?× find_by → find_by!|60× find_by → find_by!/, out.string)
      assert_match(/Suggestions:/, out.string)
    end
  end

  def test_cli_title_description_and_final_diff
    with_repo do |repo|
      build_feature_branch(repo)
      out = StringIO.new
      PrScore::CLI.new(["-C", repo.dir, "--title", "Update", "--description", "Because."], out: out).run

      assert_match(/^Final diff: Easy \(5\.78\)   effective lines: 47\.0$/, out.string)
      assert_match(/^Title and description: clarity 60%$/, out.string)
    end
  end

  def test_cli_reads_patches_commits_or_a_diff_from_stdin
    with_repo do |repo|
      build_feature_branch(repo)
      expected = pr_score(repo, "main..feature")["commits"]

      assert_equal expected, pr_score(repo, "-", stdin: sh(repo.dir, "git", "format-patch", "--stdout", "main"))["commits"]
      assert_equal expected.reverse, pr_score(repo, "-", stdin: sh(repo.dir, "git", "log", "--oneline", "main.."))["commits"]

      diff = pr_score(repo, "-", stdin: sh(repo.dir, "git", "diff", "HEAD~1"))
      assert_equal expected.last["load"], diff["complexity"]
      assert_empty diff["suggestions"], "a diff has no message to complain about"
    end
  end

  def test_cli_lint_prints_only_the_problems
    with_repo do |repo|
      build_feature_branch(repo)
      lint = lambda do |*args|
        out = StringIO.new
        err = StringIO.new
        [PrScore::CLI.new(["-C", repo.dir, "--lint", *args], out: out, err: err).run, out.string, err.string]
      end

      code, out, = lint.("main..feature")
      assert_equal 1, code
      assert_equal 2, out.lines.size
      assert(out.lines.all? { _1.start_with?(sh(repo.dir, "git", "rev-parse", "HEAD")[0, 10]) })

      assert_equal [0, "", ""], lint.("feature~1")
      assert_equal [1, "", "pr_score: complexity 1.58 is above 1.0\n"], lint.("--max-complexity", "1", "feature~1")
    end
  end

  # A local main is often behind, and then main..HEAD has commits of other people.
  def test_cli_default_base_is_the_remote_one
    with_repo do |repo|
      build_feature_branch(repo)
      sh(repo.dir, "git", "update-ref", "refs/remotes/origin/main", "feature~1")
      sh(repo.dir, "git", "symbolic-ref", "refs/remotes/origin/HEAD", "refs/remotes/origin/main")

      assert_equal ["wip"], pr_score(repo)["commits"].map { _1["subject"] }
    end
  end

  def test_cli_base_and_head
    with_repo do |repo|
      build_feature_branch(repo)
      subjects = ->(*args) { pr_score(repo, *args)["commits"].map { _1["subject"] } }

      assert_equal ["Raise on missing users"], subjects.("--base", "main", "--head", "feature~1")
      assert_equal ["wip"], subjects.("--base", "feature~1")
      assert_equal ["Raise on missing users"], subjects.("--head", "feature~1")
      assert_match(/not both/, cli_error("--base", "main", "main..feature"))
    end
  end

  def test_cli_description_file
    with_repo do |repo|
      build_feature_branch(repo)
      repo.write("empty.md", "")
      repo.write("description.md", "Perché Stripe va in timeout.")
      issues = ->(*args, **opts) { pr_score(repo, *args, **opts).dig("message", "message_issues").map { _1["code"] } }

      assert_equal ["missing_body"], issues.("--description-file", "#{repo.dir}/empty.md", "main..feature")
      assert_empty issues.("--description-file", "#{repo.dir}/description.md", "main..feature")
      assert_empty issues.("--description-file", "-", "main..feature", stdin: "Stripe times out.")
      assert_match(/No such file/, cli_error("--description-file", "nope.md", "main..feature"))
      assert_match(/stdin/, cli_error("--description-file", "-", "-"))
    end
  end

  def test_cli_empty_stdin_is_an_error
    err = StringIO.new
    assert_equal 2, PrScore::CLI.new(["-"], stdin: StringIO.new(""), out: StringIO.new, err: err).run
    assert_match(/nothing to score/, err.string)
  end

  # `pr_score | head -1` closes the pipe before the end of the output.
  def test_cli_closed_pipe_is_not_an_error
    with_repo do |repo|
      build_feature_branch(repo)
      reader, writer = IO.pipe
      reader.close
      writer.sync = true
      err = StringIO.new

      assert_equal 0, PrScore::CLI.new(["-C", repo.dir], out: writer, err: err).run
      assert_empty err.string
    end
  end

  def test_cli_verbose_explains_each_score_on_stderr
    with_repo do |repo|
      build_feature_branch(repo)
      out = StringIO.new
      err = StringIO.new
      PrScore::CLI.new(["-C", repo.dir, "--json", "-v", "main..feature"], out: out, err: err).run

      assert_equal 2, JSON.parse(out.string)["commits"].size
      rename, wip = sh(repo.dir, "git", "rev-list", "--reverse", "--abbrev-commit", "--abbrev=10", "main..feature").split
      assert_equal <<~TEXT, err.string
        #{rename} Raise on missing users
          lines      120 = 0 noise + 0 moved + 120 substituted + 0 repeated + 0 test + 0 novel + 0 blank
          effective  2.0 = 0 novel + 0.5 × 0 test + 0.05 × 0 moved + 0.05 × 0 repeated + 2 × 1 distinct edits
          weight     2.0 = 2.0 × (1 + 0.15 × 0 extra directories)
          complexity 1.58 = log2(1 + 2.0)
          clarity    100% = 100%
        #{wip} wip
          lines      45 = 0 noise + 0 moved + 0 substituted + 0 repeated + 0 test + 45 novel + 0 blank
          effective  45.0 = 45 novel + 0.5 × 0 test + 0.05 × 0 moved + 0.05 × 0 repeated + 2 × 0 distinct edits
          weight     45.0 = 45.0 × (1 + 0.15 × 0 extra directories)
          complexity 5.52 = log2(1 + 45.0)
          clarity    25% = 100% - 40% vague_subject - 35% missing_body
        final diff
          lines      165 = 0 noise + 0 moved + 120 substituted + 0 repeated + 0 test + 45 novel + 0 blank
          effective  47.0 = 45 novel + 0.5 × 0 test + 0.05 × 0 moved + 0.05 × 0 repeated + 2 × 1 distinct edits
          weight     54.05 = 47.0 × (1 + 0.15 × 1 extra directories)
          complexity 5.78 = log2(1 + 54.05)
        total
          complexity 5.54 = log2(1 + 45.0 heaviest commit + 0.3 × 2.0 other commits)
      TEXT
    end
  end

  def test_cli_more_verbose_shows_the_lines_behind_the_numbers
    with_repo do |repo|
      repo.write("app/a.rb", (1..4).map { "old_name(#{_1})\n" }.join + "moved = 1\n")
      repo.commit("Add first file")
      repo.write("app/a.rb", (1..4).map { "new_name(#{_1})\n" }.join)
      repo.write("lib/b.rb", "moved = 1\n\n#{"end\n" * 4}novel = 1\n")
      repo.write("Gemfile.lock", "gem\n" * 5)
      repo.commit("Change some files")
      explain = lambda do |flag|
        err = StringIO.new
        PrScore::CLI.new(["-C", repo.dir, flag, "HEAD"], out: StringIO.new, err: err).run
        err.string
      end

      details = <<-TEXT
             moved: 1× moved = 1
             edits: 4× old_name → new_name
             repeated: 3× end
             novel: 2× lib/b.rb
             directories: app, lib
      TEXT
      refute_includes explain.("-v"), "directories:"
      assert_includes explain.("-vv"), details
      refute_includes explain.("-vv"), "+ novel = 1"

      assert_includes explain.("-vvv"), <<-TEXT
  Gemfile.lock
    noise        5 lines
  app/a.rb
    substituted  - old_name(1)
      TEXT
      assert_includes explain.("-vvv"), <<-TEXT
  lib/b.rb
    moved        + moved = 1
    novel        + end
    repeated     + end
    repeated     + end
    repeated     + end
    novel        + novel = 1
      TEXT
    end
  end

  def test_cli_version
    out = StringIO.new
    assert_equal 0, PrScore::CLI.new(["-V"], out: out).run
    assert_equal "#{PrScore::VERSION}\n", out.string
  end

  def test_cli_bad_rev
    with_repo do |repo|
      repo.write("a.rb", "x\n")
      repo.commit("Add a file here")
      err = StringIO.new
      assert_equal 2, PrScore::CLI.new(["-C", repo.dir, "nope"], out: StringIO.new, err: err).run
      assert_match(/pr_score: git/, err.string)
    end
  end

  private

  def cli_error(*args)
    err = StringIO.new
    assert_equal 2, PrScore::CLI.new(args, stdin: StringIO.new("x"), out: StringIO.new, err: err).run
    err.string
  end

  def pr_score(repo, *args, stdin: "")
    out = StringIO.new
    PrScore::CLI.new(["-C", repo.dir, "--json", *args], stdin: StringIO.new(stdin), out: out).run
    JSON.parse(out.string)
  end
end

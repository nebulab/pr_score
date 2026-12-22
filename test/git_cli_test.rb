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

      assert_equal 1, PrScore::CLI.new(["-C", repo.dir, "--min-clarity", "0.8", "main..feature"], out: StringIO.new).run
      assert_equal 1, PrScore::CLI.new(["-C", repo.dir, "--max-complexity", "1", "main..feature"], out: StringIO.new).run
    end
  end

  def test_cli_text_defaults_to_main
    with_repo do |repo|
      build_feature_branch(repo)
      out = StringIO.new
      PrScore::CLI.new(["-C", repo.dir], out: out).run
      assert_match(/PR complexity: [\d.]+ \(\w+\)/, out.string)
      assert_match(/1\d?× find_by → find_by!|60× find_by → find_by!/, out.string)
      assert_match(/Suggestions:/, out.string)
    end
  end

  def test_cli_title_description_and_final_diff
    with_repo do |repo|
      build_feature_branch(repo)
      out = StringIO.new
      PrScore::CLI.new(["-C", repo.dir, "--title", "Update", "--description", "Because."], out: out).run

      assert_match(/^Final diff: load [\d.]+/, out.string)
      assert_match(/^Title and description: clarity 0\.6/, out.string)
    end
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
end

# frozen_string_literal: true

require_relative "test_helper"

class GitTest < Minitest::Test
  include TestRepo

  def test_score_one_commit
    with_repo do |repo|
      repo.write("a.rb", "x = 1\n")
      score = PrScore.commit(repo.commit("Add first file"), repo: repo.dir)

      assert_equal "Add first file", score.commit.subject
      assert_equal 1.0, score.load
    end
  end

  def test_user_git_config_does_not_change_the_score
    with_repo do |repo|
      repo.write("Gemfile.lock", (1..50).map { "gem #{_1}" }.join("\n"))
      sha = repo.commit("Add the lockfile")
      sh(repo.dir, "git", "config", "diff.noprefix", "true")

      assert_equal 50, PrScore.score(sha, repo: repo.dir).commit_scores.first.analysis.noise_lines
    end
  end

  def test_paths_with_accents
    with_repo do |repo|
      sh(repo.dir, "git", "config", "core.quotePath", "true")
      repo.write("città/a.rb", "x = 1\n")
      commit = PrScore::Git.load(repo.commit("Add a file"), repo: repo.dir).first

      assert_equal ["città/a.rb"], commit.parsed_diff.files
    end
  end

  def test_merge_commit_is_scored_by_what_it_brings_in
    with_repo do |repo|
      diverge(repo)
      sh(repo.dir, "git", "merge", "-q", "--no-ff", "main", "-m", "Merge main into feature")

      assert_equal ["main.rb"], PrScore::Git.load("HEAD", repo: repo.dir).first.parsed_diff.files
    end
  end

  def test_three_dots_leave_out_the_commits_of_the_base
    with_repo do |repo|
      diverge(repo)

      assert_equal ["Add feature file"], PrScore::Git.load("main...feature", repo: repo.dir).map(&:subject)
    end
  end

  def test_files_and_messages_that_are_not_utf8
    with_repo do |repo|
      repo.write("latin1.rb", "y = \"caf\xE9\"\n")
      sh(repo.dir, "git", "config", "i18n.commitEncoding", "UTF-8")
      sha = repo.commit("Add caf\xE9 file")

      assert_equal 1, PrScore.score(sha, repo: repo.dir).commit_scores.first.analysis.novel_lines
    end
  end

  def test_final_diff_of_a_range_ignores_undone_work
    with_repo do |repo|
      diverge(repo)
      repo.write("draft.rb", "d = 1\n")
      first = repo.commit("Add draft file")
      FileUtils.rm(File.join(repo.dir, "draft.rb"))
      last = repo.commit("Drop draft file")

      assert_equal ["feature.rb"], files_in_final_diff("main..feature", repo)
      assert_equal ["feature.rb"], files_in_final_diff("main..", repo)
      assert_empty files_in_final_diff([first, last], repo)
      assert_empty files_in_final_diff([last, first], repo), "newest first, like git log"
    end
  end

  def test_final_diff_of_a_root_commit
    with_repo do |repo|
      repo.write("a.rb", "x = 1\n")

      assert_equal ["a.rb"], files_in_final_diff(repo.commit("Add first file"), repo)
    end
  end

  def test_commits_that_do_not_follow_each_other_have_no_final_diff
    with_repo do |repo|
      diverge(repo)

      assert_nil PrScore::Git.final_diff(%w[main feature], repo: repo.dir)
    end
  end

  private

  def files_in_final_diff(revs, repo)
    diff = PrScore::Git.final_diff(revs, repo: repo.dir)
    refute_nil diff

    PrScore::DiffParser.parse(diff).files
  end

  # main and feature each get one commit after the point where they split.
  def diverge(repo)
    repo.write("a.rb", "x = 1\n")
    repo.commit("Add first file")
    repo.branch("feature")
    repo.write("feature.rb", "f = 1\n")
    repo.commit("Add feature file")
    sh(repo.dir, "git", "checkout", "-q", "main")
    repo.write("main.rb", "m = 1\n")
    repo.commit("Add main file")
    sh(repo.dir, "git", "checkout", "-q", "feature")
  end
end

# frozen_string_literal: true

require_relative "test_helper"

class PatchesTest < Minitest::Test
  include TestRepo

  SUBJECT = "Aggiungi un file perché serve e poi un oggetto molto lungo che viene spezzato su più righe"
  BODY = "Corpo con più righe.\n\n---\n\n- dettagli sotto la riga"

  # The same commits must get the same score from the repository and from their patches.
  def test_patches_match_the_repository
    with_repo do |repo|
      sh(repo.dir, "git", "config", "core.quotePath", "true")
      repo.write("a.rb", "x = 1\n")
      repo.commit("Add first file")
      repo.write("città/b.rb", "-- sql comment\ny = 2\n")
      repo.commit("#{SUBJECT}\n\n#{BODY}")
      repo.write("a.rb", "x = 2\n")
      repo.commit("Change the first file")

      from_repo = PrScore.score("HEAD~2..HEAD", repo: repo.dir)
      from_patches = PrScore::Report.new(PrScore::Patches.parse(sh(repo.dir, "git", "format-patch", "--stdout", "HEAD~2")))

      assert_equal [SUBJECT, BODY], from_patches.commit_scores.first.commit.then { [_1.subject, _1.body] }
      assert_equal from_repo.to_h[:commits], from_patches.to_h[:commits]
    end
  end

  # GitHub's patches have no signature after the diff.
  def test_patches_without_signature
    patch = "From #{'a' * 40} Mon Sep 17 00:00:00 2001\nFrom: T <t@e.com>\nDate: today\nSubject: [PATCH 1/4] Add a file\n\n---\n " \
            "a.rb | 1 +\n\ndiff --git a/a.rb b/a.rb\n--- /dev/null\n+++ b/a.rb\n@@ -0,0 +1 @@\n+x = 1\n\n"
    commit = PrScore::Patches.parse(patch).first

    assert_equal ["a" * 40, "Add a file", ""], [commit.sha, commit.subject, commit.body]
    assert_equal ["x = 1"], commit.parsed_diff.lines.map(&:text)
  end
end

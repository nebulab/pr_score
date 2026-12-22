# frozen_string_literal: true

require "open3"

module PrScore
  # Loads commits from a local git repository.
  module Git
    Error = Class.new(StandardError)

    # NOTE: `diff-tree` is plumbing, so the user's diff.* settings can't change the score.
    # The rename limit is the one setting it still reads, so it is set here.
    DIFF_TREE = %w[-c core.quotePath=false diff-tree -p --root --no-commit-id --diff-merges=first-parent
                   --no-color --no-ext-diff --no-textconv -M -C -l1000 -U3].freeze

    module_function

    # Accepts SHAs, refs, or ranges ("main..HEAD"). Ranges are expanded oldest-first;
    # merge commits are skipped. "main...HEAD" means the same as "main..HEAD".
    def load(revs, repo: Dir.pwd)
      shas = Array(revs).flat_map { |rev| rev.include?("..") ? expand(rev, repo) : [resolve(rev, repo)] }
      shas.uniq.map { commit(_1, repo) }
    end

    def commit(sha, repo)
      meta = git(repo, "show", "-s", "--format=%H%x00%s%x00%b", sha)
      full_sha, subject, body = meta.split("\0", 3)
      diff = git(repo, *DIFF_TREE, full_sha)
      Commit.new(sha: full_sha, subject: subject, body: body.to_s.strip, diff: diff)
    end

    def expand(range, repo) = git(repo, "rev-list", "--reverse", "--no-merges", range.sub("...", "..")).split

    def resolve(rev, repo) = git(repo, "rev-parse", "--verify", "#{rev}^{commit}").strip

    def git(repo, *args)
      out, err, status = Open3.capture3("git", "-C", repo, *args)
      raise Error, "git #{args.join(' ')} failed: #{err.strip}" unless status.success?

      # Old files and messages may not be UTF-8: keep them readable instead of failing.
      out.force_encoding(Encoding::UTF_8).scrub
    end
  end
end

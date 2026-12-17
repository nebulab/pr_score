# frozen_string_literal: true

require "open3"

module PrScore
  # Loads commits from a local git repository.
  module Git
    Error = Class.new(StandardError)

    module_function

    # Accepts SHAs, refs, or ranges ("main..HEAD"). Ranges are expanded oldest-first;
    # merge commits are skipped.
    def load(revs, repo: Dir.pwd)
      shas = Array(revs).flat_map { |rev| rev.include?("..") ? expand(rev, repo) : [resolve(rev, repo)] }
      shas.uniq.map { commit(_1, repo) }
    end

    def commit(sha, repo)
      meta = git(repo, "show", "-s", "--format=%H%x00%s%x00%b", sha)
      full_sha, subject, body = meta.split("\0", 3)
      diff = git(repo, "show", "--format=", "--no-color", "--no-ext-diff", "-M", "-C", "-U3", full_sha)
      Commit.new(sha: full_sha, subject: subject, body: body.to_s.strip, diff: diff)
    end

    def expand(range, repo) = git(repo, "rev-list", "--reverse", "--no-merges", range).split

    def resolve(rev, repo) = git(repo, "rev-parse", "--verify", "#{rev}^{commit}").strip

    def git(repo, *args)
      out, err, status = Open3.capture3("git", "-C", repo, *args)
      raise Error, "git #{args.join(' ')} failed: #{err.strip}" unless status.success?

      out
    end
  end
end

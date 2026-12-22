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
    EMPTY_TREE = "4b825dc642cb6eb9a060e54bf8d69288fbee4904"

    module_function

    # Accepts SHAs, refs, or ranges ("main..HEAD"). Ranges are expanded oldest-first;
    # merge commits are skipped. "main...HEAD" means the same as "main..HEAD".
    def load(revs, repo: Dir.pwd) = stream(revs, repo: repo).to_a

    # Like load, but reads each commit only when it is needed.
    def stream(revs, repo: Dir.pwd)
      shas = Array(revs).flat_map { |rev| rev.include?("..") ? expand(rev, repo) : [resolve(rev, repo)] }
      shas.uniq.lazy.map { commit(_1, repo) }
    end

    # What is left to review once all the commits are applied. Work that a later commit undoes
    # is not in it. Returns nil when the commits don't follow each other: there is no such diff.
    def final_diff(revs, repo: Dir.pwd)
      revs = Array(revs)
      from, to = revs.one? && revs.first.include?("..") ? ends_of_range(revs.first, repo) : ends_of_list(revs, repo)
      git(repo, *DIFF_TREE, from, to) if from && to
    end

    def ends_of_range(range, repo)
      base, tip = range.split(/\.{2,3}/, 2).map { resolve(_1.empty? ? "HEAD" : _1, repo) }
      [merge_base(base, tip, repo), tip]
    end

    # The list can be oldest first or newest first, like the output of `git log`.
    def ends_of_list(revs, repo)
      shas = revs.map { resolve(_1, repo) }.uniq
      parents = shas.to_h { [_1, git(repo, "show", "-s", "--format=%P", _1).split.first] }
      oldest_first = [shas, shas.reverse].find { |list| list.each_cons(2).all? { |a, b| parents[b] == a } }
      [parents[oldest_first.first] || EMPTY_TREE, oldest_first.last] if oldest_first&.any?
    end

    def merge_base(base, tip, repo)
      git(repo, "merge-base", base, tip).strip
    rescue Error
      nil # no common history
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

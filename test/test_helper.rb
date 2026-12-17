# frozen_string_literal: true

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "pr_score"
require "pr_score/cli"
require "minitest/autorun"
require "tmpdir"
require "fileutils"
require "open3"

module TestRepo
  # Creates a throwaway repo, yields a helper, cleans up.
  def with_repo
    Dir.mktmpdir("pr_score") do |dir|
      sh(dir, "git", "init", "-q", "-b", "main")
      sh(dir, "git", "config", "user.email", "test@example.com")
      sh(dir, "git", "config", "user.name", "Test")
      sh(dir, "git", "config", "commit.gpgsign", "false")
      yield Repo.new(dir)
    end
  end

  def sh(dir, *cmd)
    out, err, st = Open3.capture3(*cmd, chdir: dir)
    raise "#{cmd.join(' ')}: #{err}" unless st.success?

    out
  end

  class Repo
    include TestRepo
    attr_reader :dir

    def initialize(dir) = @dir = dir

    def write(path, content)
      full = File.join(dir, path)
      FileUtils.mkdir_p(File.dirname(full))
      File.write(full, content)
    end

    def commit(message)
      sh(dir, "git", "add", "-A")
      sh(dir, "git", "commit", "-q", "-m", message)
      sh(dir, "git", "rev-parse", "HEAD").strip
    end

    def branch(name) = sh(dir, "git", "checkout", "-q", "-b", name)
  end
end

module DiffBuilders
  def unified(file, dels, adds)
    body = dels.map { "-#{_1}" } + adds.map { "+#{_1}" }
    <<~DIFF
      diff --git a/#{file} b/#{file}
      index 1111111..2222222 100644
      --- a/#{file}
      +++ b/#{file}
      @@ -1,#{dels.size} +1,#{adds.size} @@
      #{body.join("\n")}
    DIFF
  end

  def commit_for(diff, subject: "Do the thing properly", body: "")
    PrScore::Commit.new(sha: "abc123", subject: subject, body: body, diff: diff)
  end
end

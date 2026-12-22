# frozen_string_literal: true

module PrScore
  # Reads the commits in the output of `git format-patch --stdout`, the format that GitHub and
  # GitLab use for the .patch file of a PR. No repository is needed.
  module Patches
    START = /^From (\h{40,64}) Mon Sep 17 00:00:00 2001$/ # git always writes this same date
    SIGNATURE = /^-- \n[^\n]*\n*\z/
    ENCODED_WORD = /=\?UTF-8\?q\?(.*?)\?=/i

    module_function

    def parse(text)
      _, *shas_and_patches = String.new(text, encoding: Encoding::UTF_8).scrub.split(START)
      shas_and_patches.each_slice(2).map { |sha, patch| commit(sha, patch) }
    end

    def commit(sha, patch)
      headers, rest = patch.split("\n\n", 2)
      message, diff = rest.to_s.split(/^(?=diff --git )/, 2)
      Commit.new(sha: sha, subject: subject(headers), body: body(message), diff: diff.to_s.sub(SIGNATURE, ""))
    end

    # Git splits a long subject over more lines, and encodes it when it is not ASCII.
    def subject(headers)
      unfolded = headers.gsub(/\?=\n =\?/, "?==?").gsub(/\n /, " ")
      unfolded[/^Subject: (?:\[PATCH[^\]]*\] ?)?(.*)$/, 1].to_s
              .gsub(ENCODED_WORD) { $1.tr("_", " ").unpack1("M") }.force_encoding(Encoding::UTF_8)
    end

    # The last "---" ends the message and starts the list of files. The message can have its own.
    def body(message) = message.to_s.rpartition(/^---\n/).first.strip
  end
end

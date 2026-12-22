# frozen_string_literal: true

module PrScore
  # A single changed line in a diff.
  #   sign: :add or :del
  #   file: path the line belongs to (new path, or old path for deleted files)
  #   hunk: index of the hunk within the whole diff, used to pair -/+ lines locally
  Line = Data.define(:sign, :text, :file, :hunk)

  # Parses `git show` / `git diff` unified output into changed lines and touched files.
  class DiffParser
    SAME_PATHS = /\Adiff --git (.+) \1\z/ # only without prefixes: "a/x b/x" are never the same
    PREFIXED_PATHS = %r{\Adiff --git [a-z]/(.+) [a-z]/(.+)\z}

    QUOTED_PATH = /"((?:[^"\\]|\\.)*)"/

    Result = Data.define(:lines, :files, :binary_files, :renamed_files)

    def self.parse(diff) = new(diff).parse

    def initialize(diff)
      @diff = String.new(diff.to_s, encoding: Encoding::UTF_8).scrub
    end

    def parse
      lines = []
      files = []
      binary = []
      renamed = []
      old_path = new_path = nil
      prefix = nil
      hunk = -1
      in_header = false

      @diff.each_line(chomp: true) do |raw|
        raw = unquote(raw) if in_header || raw.start_with?("diff --git ")

        if (m = raw.match(SAME_PATHS) || raw.match(PREFIXED_PATHS))
          old_path, new_path = m[1], m[2] || m[1]
          prefix = m[2] ? "[a-z]/" : ""
          files << new_path
          in_header = true
          next
        end

        if raw.start_with?("@@ ")
          hunk += 1
          in_header = false
          next
        end

        if in_header
          case raw
          when /\A--- #{prefix}(.+?)\t?\z/ then old_path = Regexp.last_match(1)
          when %r{\A\+\+\+ /dev/null\z} then new_path = old_path
          when /\A\+\+\+ #{prefix}(.+?)\t?\z/ then new_path = Regexp.last_match(1)
          when /\Arename to (.+)\z/ then renamed << Regexp.last_match(1)
          when /\ABinary files / then binary << new_path
          end
          next
        end

        next if hunk.negative?

        case raw[0]
        when "+" then lines << Line.new(sign: :add, text: raw[1..], file: new_path, hunk: hunk)
        when "-" then lines << Line.new(sign: :del, text: raw[1..], file: new_path, hunk: hunk)
        end
      end

      Result.new(lines: lines, files: files.uniq, binary_files: binary.compact.uniq, renamed_files: renamed.uniq)
    end

    private

    # Git writes "citt\303\240.rb" for città.rb.
    def unquote(header)
      header.gsub(QUOTED_PATH) do
        $1.b.gsub(/\\([0-7]{3}|.)/n) { $1.size == 3 ? $1.oct.chr : $1 }.force_encoding(Encoding::UTF_8).scrub
      end
    end
  end
end

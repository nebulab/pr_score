# frozen_string_literal: true

require "zlib"

module PrScore
  # Turns raw changed lines into an "effective size": how much distinct change a reviewer
  # actually has to reason about.
  #
  # Pipeline:
  #   1. noise      – lockfiles, schema dumps, snapshots, vendored code are dropped
  #   2. moved      – a deleted line that reappears as an added line (whitespace-insensitive)
  #                   is a move or re-indent, nearly free to review
  #   3. substituted – -/+ pairs inside the same hunk that differ by the same token edit
  #                   (`find_by` → `find_by!`, `Foo` → `Bar`, `(a)` → `(a, b)`) form a cluster;
  #                   a cluster costs a flat amount however many lines it spans
  #   4. repeated   – the same line added/removed many times (magic comments, a new
  #                   include in every file): first copy counts, the rest are nearly free
  #   5. test       – new lines in test files, easier to read than the code they check
  #   6. novel      – everything else, counted line by line
  class DiffAnalysis
    # buckets: the lines that ended up in each step, by name. Blank lines have their own.
    Result = Data.define(:buckets, :substitutions, :effective_size, :compression_ratio) do
      def raw_lines = buckets.values.sum(&:size)
      def noise_lines = buckets[:noise].size
      def blank_lines = buckets[:blank].size
      def moved_lines = buckets[:moved].size
      def substituted_lines = buckets[:substituted].size
      def repeated_lines = buckets[:repeated].size
      def test_lines = buckets[:test].size
      def novel_lines = buckets[:novel].size

      def new_lines = novel_lines + test_lines

      def mechanical_lines = moved_lines + substituted_lines + repeated_lines

      def mechanical_ratio
        relevant = mechanical_lines + new_lines
        relevant.zero? ? 0.0 : mechanical_lines.fdiv(relevant)
      end
    end

    TOKEN = /[A-Za-z_]\w*[!?]?|\d+(?:\.\d+)?|\S/
    MAX_EDIT_TOKENS = 8

    def initialize(lines, config: PrScore.config)
      @lines = lines
      @config = config
    end

    def call
      noise, relevant = @lines.partition { noise?(_1.file) }
      blank, relevant = relevant.partition { _1.text.strip.empty? }

      moved, rest = split_moved(relevant)
      clusters, rest = split_substitutions(rest)
      substituted = clusters.values.flatten
      repeated, rest = split_repeated(rest)
      test, novel = rest.partition { test?(_1.file) }

      effective = novel.size +
                  test.size * @config.test_line_weight +
                  (moved.size + repeated.size) * @config.moved_line_weight +
                  clusters.size * @config.cluster_cost

      Result.new(
        buckets: { noise:, blank:, moved:, substituted:, repeated:, test:, novel: },
        substitutions: clusters.transform_values(&:size).sort_by { -_2 }.to_h,
        effective_size: effective.round(2),
        compression_ratio: compression_ratio(relevant)
      )
    end

    private

    def noise?(file) = file && @config.noise_patterns.any? { file.match?(_1) }

    def test?(file) = file && @config.test_patterns.any? { file.match?(_1) }

    def normalize(text) = text.strip.squeeze(" \t")

    # Multiset match of deleted vs added lines, ignoring whitespace.
    def split_moved(lines)
      dels = lines.select { _1.sign == :del }.group_by { normalize(_1.text) }
      adds = lines.select { _1.sign == :add }.group_by { normalize(_1.text) }

      moved = []
      (dels.keys & adds.keys).each do |key|
        n = [dels[key].size, adds[key].size].min
        moved.concat(dels[key].first(n), adds[key].first(n))
      end

      moved_ids = moved.to_h { [_1.object_id, true] }
      [moved, lines.reject { moved_ids[_1.object_id] }]
    end

    # The same line added (or removed) many times, e.g. a magic comment across 300 files:
    # the first occurrence is reviewed, the copies are nearly free.
    def split_repeated(lines)
      repeated = lines.group_by { [_1.sign, normalize(_1.text)] }
                      .values
                      .select { _1.size >= @config.min_cluster_size }
                      .flat_map { _1.drop(1) }
      ids = repeated.to_h { [_1.object_id, true] }
      [repeated, lines.reject { ids[_1.object_id] }]
    end

    # Pairs -/+ lines positionally inside each hunk and groups pairs by their token edit.
    def split_substitutions(lines)
      by_edit = Hash.new { |h, k| h[k] = [] }

      lines.group_by(&:hunk).each_value do |hunk_lines|
        dels = hunk_lines.select { _1.sign == :del }
        adds = hunk_lines.select { _1.sign == :add }
        dels.zip(adds).each do |del, add|
          next unless add

          edit = token_edit(del.text, add.text)
          by_edit[edit] << [del, add] if edit
        end
      end

      clusters = by_edit.select { |_, pairs| pairs.size >= @config.min_cluster_size }
      clustered = clusters.values.flatten.to_h { [_1.object_id, true] }

      [clusters.transform_keys { |(from, to)| "#{from} → #{to}" }, lines.reject { clustered[_1.object_id] }]
    end

    # Returns [from, to] describing the single edit that turns `old` into `new`, or nil.
    def token_edit(old, new)
      a = old.scan(TOKEN)
      b = new.scan(TOKEN)
      return if a == b

      if a.size == b.size
        diffs = a.zip(b).reject { _1 == _2 }.uniq
        return diffs.first if diffs.size == 1
      end

      prefix = 0
      prefix += 1 while prefix < a.size && prefix < b.size && a[prefix] == b[prefix]
      suffix = 0
      suffix += 1 while suffix < a.size - prefix && suffix < b.size - prefix && a[-1 - suffix] == b[-1 - suffix]

      from = a[prefix...(a.size - suffix)]
      to = b[prefix...(b.size - suffix)]
      return if from.size > MAX_EDIT_TOKENS || to.size > MAX_EDIT_TOKENS

      [from.join(" "), to.join(" ")]
    end

    def compression_ratio(lines)
      text = lines.map(&:text).join("\n")
      return 1.0 if text.empty?

      (Zlib::Deflate.deflate(text).bytesize.fdiv(text.bytesize)).clamp(0.0, 1.0).round(3)
    end
  end
end

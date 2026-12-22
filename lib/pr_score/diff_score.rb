# frozen_string_literal: true

module PrScore
  # How hard a diff is to review, wherever the diff comes from.
  class DiffScore
    include Graded

    attr_reader :parsed_diff

    def initialize(parsed_diff, config: PrScore.config)
      @parsed_diff = parsed_diff
      @config = config
    end

    def analysis = @analysis ||= DiffAnalysis.new(parsed_diff.lines, config: @config).call

    def effective_size = analysis.effective_size

    # The directories touched, two levels deep, ignoring noise files.
    def directories
      @directories ||= parsed_diff.files
                                  .reject { |f| @config.noise_patterns.any? { f.match?(_1) } }
                                  .map { |f| File.dirname(f).split("/").first(2).join("/") }
                                  .uniq
    end

    def spread = directories.size

    # Linear review effort: effective size scaled up by how many areas are touched.
    def weight
      @weight ||= effective_size * (1 + @config.spread_weight * [spread - 1, 0].max)
    end

    # Cognitive load: logarithmic in weight (the 500th line costs less than the 5th).
    def load = @load ||= PrScore.load_for(weight)

    # The same measure as the complexity of a PR.
    def complexity = load

    def flags
      @flags ||= [].tap do |f|
        f << :mixed_mechanical if mixed_mechanical?
        f << :binary_files if parsed_diff.binary_files.any?
        f << :mostly_noise if analysis.raw_lines.positive? && analysis.noise_lines > analysis.raw_lines * 0.8
      end
    end

    # A rename/replace cluster sitting next to a meaningful amount of hand-written change:
    # the classic "rename + sneaky fix" commit. Moves don't count (reordering is normal).
    def mixed_mechanical?
      subst = analysis.substituted_lines
      added = analysis.new_lines
      return false if subst.zero? || added < 10

      subst.fdiv(subst + added).between?(0.3, 0.95)
    end

    def to_h
      {
        load: load,
        grade: grade,
        weight: weight.round(2),
        effective_size: effective_size,
        spread: spread,
        lines: {
          raw: analysis.raw_lines,
          noise: analysis.noise_lines,
          moved: analysis.moved_lines,
          substituted: analysis.substituted_lines,
          repeated: analysis.repeated_lines,
          test: analysis.test_lines,
          novel: analysis.novel_lines
        },
        substitutions: analysis.substitutions,
        compression_ratio: analysis.compression_ratio,
        flags: flags
      }
    end
  end
end

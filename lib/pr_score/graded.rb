# frozen_string_literal: true

module PrScore
  # Puts a complexity into words.
  module Graded
    def grade = @config.grades.find { |_, max| complexity < max }&.first

    # The grade, then the number: "Very easy (3.46)".
    def rating
      return complexity.to_s unless grade

      "#{grade.to_s.tr("_", " ").capitalize} (#{complexity})"
    end
  end
end

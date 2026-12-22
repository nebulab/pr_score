# frozen_string_literal: true

module PrScore
  # Deterministic checks on a commit message. Each issue carries a weight;
  # clarity = 1 - sum(weights), floored at 0. A part that is nil is not there yet, so it is not
  # checked. An empty body does count as missing.
  class MessageCheck
    Issue = Data.define(:code, :weight, :message)

    NON_IMPERATIVE = /\A(added|adds|adding|fixed|fixes|fixing|updated|updates|updating|removed|removes|removing|changed|changes|changing|implemented|implements|implementing|refactored|refactors|refactoring|renamed|renames|renaming|moved|moves|moving|created|creates|creating)\b/i
    CONVENTIONAL_PREFIX = /\A[a-z]+(\([^)]*\))?!?:\s*/
    TICKET_PREFIX = /\A\[?[A-Z][A-Z0-9]+-\d+\]?:?\s*/
    # "(#123)" appended by GitHub squash merges, advisory ids, etc.
    TRAILING_REF = /\s*\((#\d+|GHSA-[\w-]+|CVE-[\d-]+|[A-Z][A-Z0-9]+-\d+)\)\z/

    def initialize(subject:, body:, effective_size:, config: PrScore.config)
      @checks_subject = !subject.nil?
      @checks_body = @checks_subject || !body.nil?
      @subject = subject.to_s.strip
      @body = body.to_s.sub(/\A(\s*\n)+/, "").rstrip
      @effective_size = effective_size
      @config = config
    end

    def issues
      @issues ||= [*(subject_issues if @checks_subject), *(body_issues if @checks_body)]
    end

    def clarity = [1.0 - issues.sum(&:weight), 0.0].max.round(2)

    def to_h = { clarity: clarity, message_issues: issues.map { { code: _1.code, message: _1.message } } }

    private

    def subject_issues
      [
        check(:empty_subject, 1.0, "Subject is empty") { @subject.empty? },
        check(:subject_too_long, 0.15, "Subject is longer than #{@config.subject_max_length} chars") do
          @subject.sub(TRAILING_REF, "").size > @config.subject_max_length
        end,
        check(:vague_subject, 0.4, "Subject looks too vague to tell what changed") do
          core.match?(@config.vague_subjects) || core.split.size < 2
        end,
        check(:not_imperative, 0.1, "Subject could use the imperative mood (\"Add\", not \"Added\")") do
          core.match?(NON_IMPERATIVE)
        end,
        check(:trailing_period, 0.05, "Subject ends with a period") { @subject.end_with?(".") },
        check(:fixup, 0.5, "fixup!/squash! commit left in history") { @subject.match?(/\A(fixup|squash|amend)! /) }
      ].compact
    end

    def body_issues
      [
        check(:missing_body, 0.35,
              "Effective change is #{@effective_size.round} lines and there is no body; a short why could help") do
          @effective_size > @config.body_required_above && @body.strip.empty?
        end
      ].compact
    end

    # Subject without conventional-commit or ticket prefixes.
    def core = @core ||= @subject.sub(TICKET_PREFIX, "").sub(CONVENTIONAL_PREFIX, "").strip

    def check(code, weight, message)
      Issue.new(code: code, weight: weight, message: message) if yield
    end
  end
end

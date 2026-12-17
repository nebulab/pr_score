# frozen_string_literal: true

require_relative "test_helper"

class MessageCheckTest < Minitest::Test
  def codes(subject, body: "", size: 5)
    PrScore::MessageCheck.new(subject: subject, body: body, effective_size: size).issues.map(&:code)
  end

  def test_good_subject
    assert_empty codes("Add retry to the payment webhook")
  end

  def test_conventional_and_ticket_prefixes_are_stripped
    assert_empty codes("feat(api): Add retry to the payment webhook")
    assert_empty codes("ABC-123: Add retry to the payment webhook")
  end

  def test_vague
    %w[fix wip Update changes misc ...].each { assert_includes codes(_1), :vague_subject, _1 }
    assert_includes codes("fix: typo"), :vague_subject
  end

  def test_not_imperative
    assert_includes codes("Added retry to the webhook"), :not_imperative
    assert_includes codes("Fixing the flaky spec"), :not_imperative
  end

  def test_body_required_only_for_large_changes
    refute_includes codes("Add retry to the webhook", size: 10), :missing_body
    assert_includes codes("Add retry to the webhook", size: 200), :missing_body
    refute_includes codes("Add retry to the webhook", size: 200, body: "Because Stripe times out."), :missing_body
  end

  def test_long_and_period_and_fixup
    assert_includes codes("Add #{'x' * 80}"), :subject_too_long
    refute_includes codes("Add retry to the payment webhook so Stripe outages stop dropping events (#2597)"),
                    :subject_too_long
    assert_includes codes("Add retry to the webhook."), :trailing_period
    assert_includes codes("fixup! Add retry to the webhook"), :fixup
  end

  def test_body_wrap_ignores_urls_and_code
    long = "word " * 20
    assert_includes codes("Add a thing here", body: long), :body_not_wrapped
    refute_includes codes("Add a thing here", body: "See https://example.com/#{'a' * 80}"), :body_not_wrapped
    refute_includes codes("Add a thing here", body: "    #{'code ' * 20}"), :body_not_wrapped
  end

  def test_clarity_score
    good = PrScore::MessageCheck.new(subject: "Add retry to the webhook", body: "", effective_size: 1)
    bad = PrScore::MessageCheck.new(subject: "fix", body: "", effective_size: 500)
    assert_equal 1.0, good.clarity
    assert_operator bad.clarity, :<, 0.5
  end
end

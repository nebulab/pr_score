# frozen_string_literal: true

require_relative "test_helper"

class DiffAnalysisTest < Minitest::Test
  include DiffBuilders

  def analyze(diff) = PrScore::DiffAnalysis.new(PrScore::DiffParser.parse(diff).lines).call

  def test_repeated_rename_is_one_cluster
    dels = (1..100).map { "    User.find_by(id: ids[#{_1}])" }
    adds = (1..100).map { "    User.find_by!(id: ids[#{_1}])" }
    r = analyze(unified("app/a.rb", dels, adds))

    assert_equal 200, r.substituted_lines
    assert_equal 0, r.novel_lines
    assert_equal({ "find_by → find_by!" => 100 }, r.substitutions)
    assert_equal 2, r.effective_size
  end

  def test_argument_insertion_is_a_cluster
    dels = (1..10).map { "call(x#{_1})" }
    adds = (1..10).map { "call(x#{_1}, strict: true)" }
    r = analyze(unified("lib/a.rb", dels, adds))

    assert_equal 1, r.substitutions.size
    assert_equal 0, r.novel_lines
  end

  def test_small_unrelated_edits_stay_novel
    r = analyze(unified("lib/a.rb", ["a = 1", "b = foo"], ["a = 2", "b = bar"]))

    assert_equal 4, r.novel_lines
    assert_empty r.substitutions
  end

  def test_moved_block_is_cheap
    block = (1..40).map { "  line_#{_1} = compute(#{_1})" }
    diff = unified("lib/a.rb", block, []) + unified("lib/b.rb", [], block.map { "    #{_1.strip}" })
    r = analyze(diff)

    assert_equal 80, r.moved_lines
    assert_equal 0, r.novel_lines
    assert_in_delta 4.0, r.effective_size
  end

  def test_same_line_added_across_many_files_is_cheap
    diff = (1..300).map { unified("lib/f#{_1}.rb", [], ["# frozen_string_literal: true"]) }.join
    r = analyze(diff)

    assert_equal 1, r.novel_lines
    assert_equal 299, r.repeated_lines
    assert_operator r.effective_size, :<, 20
  end

  def test_noise_files_are_ignored
    lock = (1..500).map { "    gem-#{_1} (1.0.#{_1})" }
    r = analyze(unified("Gemfile.lock", [], lock) + unified("Gemfile", [], ['gem "rails"']))

    assert_equal 500, r.noise_lines
    assert_equal 1, r.novel_lines
  end

  def test_new_lines_in_test_files_cost_half
    lines = (1..10).map { "x#{_1} = #{_1 * 7}" }
    tests = %w[spec/a.rb spec/models/a_spec.rb test/a.rb app/test_a.py src/test_helper.rb src/a_test.go
               src/a.spec.ts src/a.test.js src/__tests__/a.js cypress/a.js]
    code = %w[app/a.rb app/spec.rb app/latest_a.rb app/contest.rb lib/inspector/a.rb src/features/a.js app/testing.rb]

    tests.each do |file|
      r = analyze(unified(file, [], lines))
      assert_equal [10, 0, 5.0], [r.test_lines, r.novel_lines, r.effective_size], file
    end
    code.each { assert_equal [0, 10], analyze(unified(_1, [], lines)).then { |r| [r.test_lines, r.novel_lines] }, _1 }
  end

  def test_blank_lines_are_ignored
    r = analyze(unified("a.rb", [], ["", "  ", "x = 1"]))
    assert_equal 1, r.novel_lines
  end

  def test_compression_ratio_lower_for_repetitive_diffs
    repetitive = analyze(unified("a.rb", [], (1..200).map { "foo(#{_1 % 3})" }))
    varied = analyze(unified("a.rb", [], (1..200).map { "v#{_1} = #{_1 * 7919 % 1000}.to_s(#{_1 % 36 + 2})" }))
    assert_operator repetitive.compression_ratio, :<, varied.compression_ratio
  end
end

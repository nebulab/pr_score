# frozen_string_literal: true

require_relative "test_helper"

class ReportTest < Minitest::Test
  include DiffBuilders

  def novel(n, file = "app/models/a.rb") = unified(file, [], (1..n).map { "x#{_1} = compute_#{_1}(#{_1 * 3}, #{file.inspect})" })

  def test_big_mechanical_commit_is_easier_than_small_novel_one
    dels = (1..300).map { "OldName.call(#{_1})" }
    adds = (1..300).map { "NewName.call(#{_1})" }
    mechanical = PrScore::CommitScore.new(commit_for(unified("lib/a.rb", dels, adds)))
    logic = PrScore::CommitScore.new(commit_for(novel(40)))

    assert_operator mechanical.load, :<, logic.load
  end

  def test_split_pr_is_easier_than_one_big_commit
    one = PrScore::Report.new([commit_for(novel(120))])
    split = PrScore::Report.new(Array.new(3) { commit_for(novel(40)) })

    assert_operator split.complexity, :<, one.complexity
  end

  def test_heavy_commit_could_be_split
    heavy = PrScore::Report.new([commit_for(novel(600), body: "Because.")])

    assert_equal ["abc123 looks heavy to review (complexity 9.23); it could be worth splitting"], heavy.suggestions
  end

  def test_spread_increases_load
    narrow = PrScore::CommitScore.new(commit_for(novel(30)))
    wide = PrScore::CommitScore.new(commit_for(%w[app/models lib/x config spec/y].map { novel(8, "#{_1}/f.rb") }.join))

    assert_equal 4, wide.spread
    assert_operator wide.load, :>, narrow.load
  end

  def test_mixed_mechanical_flag_and_suggestion
    dels = (1..40).map { "OldName.call(#{_1})" }
    adds = (1..40).map { "NewName.call(#{_1})" }
    diff = unified("lib/a.rb", dels, adds) + novel(30, "lib/b.rb")
    report = PrScore::Report.new([commit_for(diff, body: "Rename and fix.")])

    assert_includes report.commit_scores.first.flags, :mixed_mechanical
    assert_equal ["abc123 looks like it mixes a repeated edit (40× OldName → NewName) with 30 new lines; " \
                  "if the edit is mechanical, it could go in its own commit"], report.suggestions
  end

  # A rename next to new tests is still two things in one commit.
  def test_mixed_mechanical_counts_new_tests_too
    dels = (1..40).map { "OldName.call(#{_1})" }
    adds = (1..40).map { "NewName.call(#{_1})" }
    score = PrScore::CommitScore.new(commit_for(unified("lib/a.rb", dels, adds) + novel(30, "spec/b_spec.rb")))

    assert_includes score.flags, :mixed_mechanical
    assert_equal 30, score.to_h[:lines][:test]
  end

  def test_grade_and_to_h
    report = PrScore::Report.new([commit_for(novel(3))])
    assert_equal :trivial, report.grade
    h = report.to_h
    assert_equal %i[complexity grade clarity effective_size raw_lines final_diff message commits suggestions], h.keys
  end

  def test_every_score_has_a_grade
    commits = [2, 10, 40, 100, 600].map { commit_for(novel(_1)) }
    report = PrScore::Report.new(commits, final_diff: novel(10))

    assert_equal %i[trivial very_easy easy moderate hard], report.commit_scores.map(&:grade)
    assert_equal :very_easy, report.final_diff.grade
    assert_equal "very_easy", JSON.parse(JSON.generate(report.to_h))["commits"][1]["grade"]
  end

  def test_rating_puts_the_grade_before_the_number
    assert_equal "Very easy (3.46)", PrScore::CommitScore.new(commit_for(novel(10))).rating
    assert_equal "Hard (9.23)", PrScore::Report.new([commit_for(novel(600))]).rating
  end

  def test_rating_without_a_grade_is_only_the_number
    config = PrScore::Config.new
    config.grades = { easy: 3 }

    assert_equal "3.46", PrScore::CommitScore.new(commit_for(novel(10)), config: config).rating
  end

  def test_scores_arrive_one_at_a_time
    events = []
    commits = [1, 2].lazy.map { |n| commit_for(novel(n)).tap { events << "load #{n}" } }
    PrScore::Report.new(commits) { events << "score #{_1.effective_size.to_i}" }

    assert_equal ["load 1", "score 1", "load 2", "score 2"], events
  end

  def test_empty
    report = PrScore::Report.new([])
    assert_equal 0.0, report.complexity
    assert_equal :trivial, report.grade
  end

  def test_config_is_respected
    config = PrScore::Config.new
    config.body_required_above = 1
    report = PrScore::Report.new([commit_for(novel(5))], config: config)
    assert_equal 0.65, report.clarity_min
  end

  def test_final_diff_is_scored_next_to_the_commits
    report = PrScore::Report.new([commit_for(novel(40)), commit_for(novel(40, "lib/b.rb"))], final_diff: novel(40))

    assert_equal 80, report.effective_size
    assert_equal 40, report.final_diff.effective_size
    assert_equal report.final_diff.to_h, report.to_h[:final_diff]
  end

  def test_undone_work_is_reported
    commits = [commit_for(novel(40)), commit_for(novel(40, "lib/b.rb"))]
    undone = ->(final_diff) { PrScore::Report.new(commits, final_diff:).suggestions.any? { _1.include?("could be undoing") } }

    assert undone.(novel(10))
    refute undone.(novel(70))
    refute undone.(nil)
  end

  def test_description_without_title
    commits = [commit_for(novel(40))]

    assert_equal [:missing_body], PrScore::Report.new(commits, description: "").message.issues.map(&:code)
    assert_empty PrScore::Report.new(commits, description: "Stripe times out.").message.issues
  end

  def test_title_and_description
    commits = [commit_for(novel(40))]

    assert_nil PrScore::Report.new(commits).message
    vague = PrScore::Report.new(commits, title: "Update")
    assert_equal %i[vague_subject missing_body], vague.message.issues.map(&:code)
    assert(vague.suggestions.any? { _1.start_with?("Title and description: ") })

    clear = PrScore::Report.new(commits, title: "Add retry to the webhook", description: "Stripe times out. " * 20)
    assert_equal 1.0, clear.message.clarity
  end
end

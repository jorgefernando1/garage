require_relative "test_helper"
require "open3"
require "stringio"

class EpicTest < Minitest::Test
  EPIC_BIN = File.expand_path("../kit/garage/bin/epic", __dir__)
  WRITES = %i[create_issue edit_body edit_title attach blocked_by labels].freeze

  def setup
    @gh = FakeGitHub.new
    @out = StringIO.new
  end

  def plan(epic: nil, slices: nil)
    {
      "epic" => { "title" => "Big thing", "body" => "Intro #{'{{epic}}'}\n\n## Slices\n\n## Notes\n#{slices ? 'None' : 'See {{slice:2}}.'}\n" }.merge(epic || {}),
      "slices" => slices || [
        { "title" => "One", "body" => "Part of {{epic}}" },
        { "title" => "Two", "body" => "After {{slice:0}}", "blocked_by" => [0] },
        { "title" => "Three", "body" => "Third", "blocked_by" => [0, 1] }
      ]
    }
  end

  def file(plan, gh: @gh)
    text = plan.is_a?(String) ? plan : JSON.generate(plan)
    Garage::EpicFiler.new(github: gh, out: @out).file(text)
  end

  def writes = @gh.calls.select { |c| WRITES.include?(c[0]) }

  def test_order_of_calls
    file(plan)
    assert_equal %i[create_issue create_issue create_issue create_issue attach attach blocked_by attach blocked_by edit_body labels labels labels],
                 writes.map(&:first)
    assert_equal [1, 2, 3, 4], writes.first(4).map { |c| c[1] }
  end

  def test_out_of_order_slices
    file(plan(slices: [
      { "title" => "A", "body" => "a", "blocked_by" => [1] },
      { "title" => "B", "body" => "b" }
    ]))
    assert_equal %w[B A], writes.select { |c| c[0] == :create_issue }.drop(1).map { |c| c[2] }
    assert_equal [2], @gh.blockers[3]
  end

  def test_placeholders_resolved_in_every_body
    file(plan)
    bodies = writes.select { |c| %i[create_issue edit_body].include?(c[0]) }.map { |c| c[0] == :create_issue ? c[3] : c[2] }
    refute(bodies.any? { |b| b.include?("{{") })
    assert_equal "Part of #1", @gh.issue(2)["body"]
    assert_equal "After #2", @gh.issue(3)["body"]
    assert_includes @gh.issue(1)["body"], "Intro #1"
    assert_includes @gh.issue(1)["body"], "See #4."
  end

  def test_slices_unlabeled_until_last_and_garage_is_final_write
    file(plan)
    creates = writes.select { |c| c[0] == :create_issue }
    assert(creates.all? { |c| !c[4].include?("garage") })
    first_garage = writes.index { |c| c[0] == :labels && c[3].include?("garage") }
    assert_equal writes.size - 3, first_garage
    assert(writes[first_garage..].all? { |c| c[0] == :labels && c[3] == ["garage"] })
    assert_equal %w[garage] * 3, [2, 3, 4].map { |n| (label_names(n) & ["garage"]).first }
  end

  def label_names(n) = @gh.label_names(n)

  def test_checklist
    file(plan)
    expected = "Intro #1\n\n## Slices\n- [ ] #2 One (independent)\n- [ ] #3 Two (after #2)\n- [ ] #4 Three (after #2, #3)\n\n## Notes\nSee #4.\n"
    assert_equal expected, @gh.issue(1)["body"]
  end

  def test_checklist_at_end_of_text
    file(plan(epic: { "body" => "Top\n## Slices\n" }))
    assert_equal "Top\n## Slices\n- [ ] #2 One (independent)\n- [ ] #3 Two (after #2)\n- [ ] #4 Three (after #2, #3)\n", @gh.issue(1)["body"]
  end

  def test_sub_issues_and_blockers
    file(plan)
    assert_equal({ 2 => 1, 3 => 1, 4 => 1 }, @gh.parents)
    assert_equal({ 3 => [2], 4 => [2, 3] }, @gh.blockers)
  end

  def test_existing_epic
    @gh.add_issue(9, title: "Old title", body: "old", labels: ["garage"])
    existing = plan(epic: { "number" => 9 })
    existing["epic"].delete("title")
    file(existing)
    assert_equal "Old title", @gh.issue(9)["title"]
    assert_includes @gh.label_names(9), "garage:epic"
    refute_includes @gh.label_names(9), "garage"
    assert_includes @gh.issue(9)["body"], "- [ ] #10 One (independent)"
    assert_equal 1, @gh.issues.count { |_, i| i["title"] == "Old title" }
    assert_equal "epic #9 Old title", @out.string.lines.first.chomp
    assert_equal({ 10 => 9, 11 => 9, 12 => 9 }, @gh.parents)
  end

  def assert_plan_refused(pattern, plan)
    assert_refused(pattern) { file(plan) }
    assert_empty writes
  end

  def assert_refused(pattern, &block)
    error = assert_raises(Garage::Refused, &block)
    assert_match pattern, error.message
  end

  def test_invalid_plans
    assert_plan_refused(/not valid JSON/, "{nope")
    assert_plan_refused(/out of range/, plan(slices: [{ "title" => "A", "body" => "a", "blocked_by" => [5] }]))
    assert_plan_refused(/blocked by itself/, plan(slices: [{ "title" => "A", "body" => "a", "blocked_by" => [0] }]))
    assert_plan_refused(/cycle/, plan(slices: [
      { "title" => "A", "body" => "a", "blocked_by" => [1] }, { "title" => "B", "body" => "b", "blocked_by" => [0] }
    ]))
    assert_plan_refused(/unknown placeholder/, plan(slices: [{ "title" => "A", "body" => "{{nope}}" }]))
    assert_plan_refused(/out of range|unknown placeholder/, plan(slices: [{ "title" => "A", "body" => "{{slice:3}}" }]))
    assert_plan_refused(/not created before/, plan(slices: [{ "title" => "A", "body" => "{{slice:0}}" }]))
    assert_plan_refused(/## Slices/, plan(epic: { "body" => "no heading" }))
    assert_plan_refused(/twice/, plan(slices: [{ "title" => "A", "body" => "a" }, { "title" => "B", "body" => "b", "blocked_by" => [0, 0] }]))
    assert_plan_refused(/non-empty array/, plan(slices: []))
    assert_plan_refused(/title is required/, plan.tap { |p| p["epic"].delete("title") })
  end

  def failing(kind, nth)
    gh = FakeGitHub.new
    gh.fail_on(kind, nth)
    error = assert_raises(Garage::Refused) { file(plan, gh: gh) }
    [gh, error.message]
  end

  def test_failure_creating_second_slice
    gh, message = failing(:create_issue, 3)
    assert_equal 2, gh.calls.size
    assert_match(/epic #1 Big thing/, message)
    assert_match(/slice 0 #2 One/, message)
    assert_match(/not added to any Slice/, message)
  end

  def test_failure_attach
    gh, message = failing(:attach, 1)
    assert_equal 4, gh.calls.size
    assert_match(/slice 2 #4 Three/, message)
    assert_match(/not added to any Slice/, message)
  end

  def test_failure_blocked_by
    gh, message = failing(:blocked_by, 1)
    assert_equal 6, gh.calls.size
    assert_match(/not added to any Slice/, message)
  end

  def test_failure_checklist
    gh, message = failing(:edit_body, 1)
    assert_equal 9, gh.calls.size
    assert_match(/checklist/, message)
    assert_match(/not added to any Slice/, message)
  end

  def test_failure_labeling_second_slice
    gh, message = failing(:labels, 2)
    assert_equal 11, gh.calls.size
    assert_match(/only/, message)
    assert_match(/slices 0 only/, message)
    refute(gh.calls.any? { |c| c[0] == :labels && c[2] == 3 })
  end

  def test_output_one_line_per_issue
    file(plan)
    assert_equal ["epic #1 Big thing", "slice 0 #2 One", "slice 1 #3 Two", "slice 2 #4 Three"], @out.string.lines.map(&:chomp)
  end

  def with_shell(runner)
    original = Garage::Shell.method(:run)
    Garage::Shell.define_singleton_method(:run, &runner)
    yield
  ensure
    Garage::Shell.define_singleton_method(:run, original)
  end

  def test_github_passes_text_as_single_argument
    nasty = "He said \"hi\"; $(rm -rf /) `id`\nline two"
    seen = []
    runner = lambda do |*cmd, **|
      seen << cmd
      Garage::Shell::Result.new(cmd.include?("--jq") ? "42\n" : "", "", nil)
    end
    gh = Garage::GitHub.new(Dir.pwd)
    with_shell(runner) do
      assert_equal 42, gh.create_issue(nasty, nasty, labels: ["garage:epic"])
    end
    cmd = seen.first
    assert_includes cmd, "title=#{nasty}"
    assert_includes cmd, "body=#{nasty}"
    assert_includes cmd, "labels[]=garage:epic"
  end

  def test_github_sub_issue_uses_database_id
    seen = []
    runner = lambda do |*cmd, **|
      seen << cmd
      Garage::Shell::Result.new("777\n", "", nil)
    end
    with_shell(runner) do
      Garage::GitHub.new(Dir.pwd).add_sub_issue(1, 2)
    end
    assert_includes seen.last, "sub_issue_id=777"
    assert_includes seen.last, "repos/{owner}/{repo}/issues/1/sub_issues"
  end

  def test_bin_usage_and_bad_command
    out, _, status = Open3.capture3(EPIC_BIN)
    assert status.success?
    assert_match(/Usage:/, out)
    out, _, status = Open3.capture3(EPIC_BIN, "-h")
    assert status.success?
    assert_match(/epic file/, out)
    _, err, status = Open3.capture3(EPIC_BIN, "bogus")
    refute status.success?
    assert_match(/bad arguments/, err)
  end
end

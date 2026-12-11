require_relative "test_helper"
require "open3"
require "stringio"

class EpicReworkTest < Minitest::Test
  include ProjectSandbox

  EPIC_BIN = File.expand_path("../kit/garage/bin/epic", __dir__)
  WRITES = %i[create_issue edit_body edit_title attach blocked_by remove_blocked_by labels close_issue comment].freeze
  BODY = "Intro\n\n## Slices\n- [ ] #2 old\n\n## Notes\nKeep me\n".freeze

  def setup
    super
    @out = StringIO.new
    @rejected = []
    @runner = lambda do |n, reason|
      @rejected << [n, reason]
      @order_log << :reject
    end
    @order_log = []
    # Epic #1 with Slices #2 (free), #3 (handed-over Job, PR 7), #4 (free, after #2), #5 (merged).
    @gh.add_issue(1, title: "Big", body: BODY, labels: ["garage:epic"])
    [[2, "Two"], [3, "Three"], [4, "Four"], [5, "Five"]].each do |n, title|
      @gh.add_issue(n, title: title, body: "Slice #{n}\nDepends on #2\n", labels: ["garage"])
      @gh.parents[n] = 1
    end
    @gh.blockers[4] = [2]
    @gh.issues[5]["state"] = "CLOSED"
    @gh.issues[5]["state_reason"] = "completed"
    write_job("001-three", 3, "handed-over", pr: 7)
    write_job("002-five", 5, "merged")
  end

  def write_job(name, issue, stage, pr: nil)
    dir = File.join(@root, "garage", "jobs", name)
    FileUtils.mkdir_p(dir)
    File.write(File.join(dir, "job.json"), JSON.generate({ "id" => name, "issue" => issue, "stage" => stage, "pr" => pr }))
  end

  def rework(plan, gh: @gh, runner: @runner)
    text = plan.is_a?(String) ? plan : JSON.generate(plan)
    Garage::EpicReworker.new(github: gh, root: @root, out: @out, job_runner: runner).rework(text)
  end

  def writes = @gh.calls.select { |c| WRITES.include?(c[0]) }

  def plan(**parts) = { "epic" => { "number" => 1 } }.merge(parts.transform_keys(&:to_s))

  def assert_plan_refused(pattern, plan)
    error = assert_raises(Garage::Refused) { rework(plan) }
    assert_match(/\Aplan refused, nothing written/, error.message)
    assert_match pattern, error.message
    assert_empty writes
    assert_empty @rejected
  end

  def full_plan
    plan(
      add: [{ "title" => "New A", "body" => "For {{epic}}" }, { "title" => "New B", "body" => "After {{slice:0}}", "blocked_by" => [0, "#2"] }],
      edit: [{ "issue" => 4, "blocked_by" => [0] }],
      close: [{ "issue" => 3, "reason" => "No longer needed", "drop_job" => true }],
    ).tap { |p| p["epic"]["body"] = "Top {{epic}}\n\n## Slices\n\n## Notes\nTail {{slice:1}}\n" }
  end

  def test_order_of_writes
    rework(full_plan)
    assert_equal %i[create_issue create_issue attach attach blocked_by remove_blocked_by blocked_by edit_body comment close_issue edit_body labels labels],
                 writes.map(&:first)
    creates = writes.select { |c| c[0] == :create_issue }
    assert(creates.all? { |c| !c[4].include?("garage") })
    assert_equal [[:labels, "issue", 6, ["garage"], []], [:labels, "issue", 7, ["garage"], []]], writes.last(2)
    assert_equal [[3, "No longer needed"]], @rejected
    expected = "Top #1\n\n## Slices\n- [ ] #2 Two (independent)\n- [x] ~~#3 Three~~ (dropped)\n- [ ] #4 Four (after #6)\n- [x] #5 Five (independent)\n" \
               "- [ ] #6 New A (independent)\n- [ ] #7 New B (after #2, #6)\n\n## Notes\nTail #7\n"
    assert_equal expected, @gh.issue(1)["body"]
  end

  def test_drop_runs_the_runner_before_comment_and_close
    log = @order_log
    runner = ->(n, reason) { log << [:reject, n, reason] }
    rework(plan(close: [{ "issue" => 3, "reason" => "Nope", "drop_job" => true }]), runner: runner)
    assert_equal [[:reject, 3, "Nope"]], log
    assert_equal %i[comment close_issue edit_body], writes.map(&:first)
    assert_equal "CLOSED", @gh.issue(3)["state"]
    assert_equal "not_planned", @gh.issue(3)["state_reason"]
    assert_equal [:comment, "issue", 3, "Nope"], @gh.calls.find { |c| c[0] == :comment }
  end

  def test_drop_really_rejects_the_job_and_closes_its_pr
    id = job_at("handed-over", issue: 30)
    @gh.add_issue(1, title: "Epic", body: BODY, labels: ["garage:epic"])
    @gh.parents[30] = 1
    @gh.pr_states[7] = "OPEN"
    pipeline = @pipeline
    runner = ->(n, reason) { pipeline.save(pipeline.reject(pipeline.sync(pipeline.resolve(n.to_s)), reason)) }
    rework(plan(close: [{ "issue" => 30, "reason" => "Dropped for good", "drop_job" => true }]), runner: runner)
    assert_equal "rejected", @pipeline.load(id)["stage"]
    assert_includes @gh.calls, [:pr_close, 7]
    assert_equal "CLOSED", @gh.issue(30)["state"]
    assert_includes @out.string, "dropped #30 Add a thing (closed PR #7)"
    assert_includes @gh.issue(1)["body"], "- [x] ~~#30 Add a thing~~ (dropped)"
  end

  def test_rejected_job_closes_without_drop
    write_job("003-four", 4, "rejected")
    rework(plan(close: [{ "issue" => 4, "reason" => "Done with it" }]))
    assert_empty @rejected
    assert_equal "CLOSED", @gh.issue(4)["state"]
    assert_includes @out.string, "closed #4 Four\n"
    assert_includes @gh.issue(1)["body"], "- [x] ~~#4 Four~~ (dropped)"
  end

  def test_edit_blocked_by_rewrites_links_and_depends_lines
    rework(plan(edit: [{ "issue" => 4, "blocked_by" => ["#5"] }]))
    assert_includes writes, [:remove_blocked_by, 4, [2]]
    assert_includes writes, [:blocked_by, 4, [5]]
    assert_equal [5], @gh.blockers[4]
    assert_equal "Slice 4\nDepends on #5\n", @gh.issue(4)["body"]
  end

  def test_edit_to_no_blockers_removes_depends_lines
    rework(plan(edit: [{ "issue" => 4, "blocked_by" => [] }]))
    assert_equal "Slice 4\n", @gh.issue(4)["body"]
    assert_empty @gh.blockers[4]
  end

  def test_edit_body_wins_and_resolves_placeholders
    rework(plan(add: [{ "title" => "N", "body" => "n" }], edit: [{ "issue" => 4, "blocked_by" => [0], "body" => "See {{slice:0}} in {{epic}}" }]))
    assert_equal "See #6 in #1", @gh.issue(4)["body"]
    assert_equal 1, writes.count { |c| c[0] == :edit_body && c[1] == 4 }
  end

  def test_edit_without_blocked_by_leaves_links
    rework(plan(edit: [{ "issue" => 4, "body" => "new" }]))
    assert_empty(writes.select { |c| %i[blocked_by remove_blocked_by].include?(c[0]) })
    assert_equal [2], @gh.blockers[4]
    assert_equal "new", @gh.issue(4)["body"]
  end

  def test_checklist_rebuilt_from_live_state
    rework(plan(add: [{ "title" => "New", "body" => "n", "blocked_by" => ["#4"] }], close: [{ "issue" => 3, "reason" => "x", "drop_job" => true }]))
    expected = "Intro\n\n## Slices\n- [ ] #2 Two (independent)\n- [x] ~~#3 Three~~ (dropped)\n- [ ] #4 Four (after #2)\n- [x] #5 Five (independent)\n- [ ] #6 New (after #4)\n\n## Notes\nKeep me\n"
    assert_equal expected, @gh.issue(1)["body"]
  end

  def test_epic_body_replaces_text_outside_the_section
    rework(plan.tap { |p| p["epic"]["body"] = "Fresh {{epic}}\n## Slices\n" })
    assert_equal "Fresh #1\n## Slices\n- [ ] #2 Two (independent)\n- [ ] #3 Three (independent)\n- [ ] #4 Four (after #2)\n- [x] #5 Five (independent)\n", @gh.issue(1)["body"]
  end

  def test_success_output
    rework(full_plan)
    assert_equal ["epic https://github.com/me/app/issues/1 Big", "added slice 0 #6 New A", "added slice 1 #7 New B",
                  "dropped #3 Three (closed PR #7)", "Start the work with /garage run."], @out.string.lines.map(&:chomp)
  end

  def test_success_output_close_and_no_pr
    write_job("003-two", 2, "needs-info")
    rework(plan(close: [{ "issue" => 2, "reason" => "r", "drop_job" => true }], edit: [{ "issue" => 4, "blocked_by" => [] }]))
    assert_equal ["epic https://github.com/me/app/issues/1 Big", "dropped #2 Two", "Start the work with /garage run."], @out.string.lines.map(&:chomp)
  end

  def test_validation_refuses_with_nothing_written
    assert_plan_refused(/not valid JSON/, "{nope")
    assert_plan_refused(/JSON object/, "[]")
    assert_plan_refused(/epic must be an object/, {})
    assert_plan_refused(/epic.number/, { "epic" => { "number" => 0 } })
    assert_plan_refused(/add must be an array/, plan(add: "x"))
    assert_plan_refused(/non-empty single-line/, plan(add: [{ "title" => "a\nb", "body" => "x" }]))
    assert_plan_refused(/out of range/, plan(add: [{ "title" => "A", "body" => "a", "blocked_by" => [3] }]))
    assert_plan_refused(/blocked by itself/, plan(add: [{ "title" => "A", "body" => "a", "blocked_by" => [0] }]))
    assert_plan_refused(/not an add index/, plan(add: [{ "title" => "A", "body" => "a", "blocked_by" => ["x"] }]))
    assert_plan_refused(/twice/, plan(add: [{ "title" => "A", "body" => "a" }, { "title" => "B", "body" => "b", "blocked_by" => [0, 0] }]))
    assert_plan_refused(/cycle/, plan(add: [{ "title" => "A", "body" => "a", "blocked_by" => [1] }, { "title" => "B", "body" => "b", "blocked_by" => [0] }]))
    assert_plan_refused(/cycle/, plan(edit: [{ "issue" => 2, "blocked_by" => ["#4"] }]))
    assert_plan_refused(/unknown placeholder/, plan(add: [{ "title" => "A", "body" => "{{nope}}" }]))
    assert_plan_refused(/stray/, plan(add: [{ "title" => "A", "body" => "{{ oops" }]))
    assert_plan_refused(/not created before/, plan(add: [{ "title" => "A", "body" => "{{slice:0}}" }]))
    assert_plan_refused(/needs blocked_by or body/, plan(edit: [{ "issue" => 2 }]))
    assert_plan_refused(/## Slices/, plan.tap { |p| p["epic"]["body"] = "none" })
    assert_plan_refused(/reason/, plan(close: [{ "issue" => 2, "reason" => " " }]))
  end

  def test_epic_must_be_an_epic_and_have_a_slices_heading
    @gh.issues[1]["labels"] = [{ "name" => "garage" }]
    assert_plan_refused(/not an Epic/, plan)
    @gh.issues[1]["labels"] = [{ "name" => "garage:epic" }]
    @gh.issues[1]["body"] = "no heading"
    assert_plan_refused(/## Slices/, plan)
  end

  def test_edit_and_close_state_checks_name_the_issues
    assert_plan_refused(/#3 has a Job/, plan(edit: [{ "issue" => 3, "body" => "x" }]))
    @gh.add_issue(9)
    assert_plan_refused(/#9 not a sub-issue/, plan(edit: [{ "issue" => 9, "body" => "x" }]))
    assert_plan_refused(/#9 not a sub-issue/, plan(close: [{ "issue" => 9, "reason" => "r" }]))
    assert_plan_refused(/#9 not a sub-issue/, plan(add: [{ "title" => "A", "body" => "a", "blocked_by" => ["#9"] }]))
    assert_plan_refused(/#5 is already closed/, plan(close: [{ "issue" => 5, "reason" => "r" }]))
    assert_plan_refused(/#2 is listed twice/, plan(edit: [{ "issue" => 2, "body" => "a" }, { "issue" => 2, "body" => "b" }]))
    assert_plan_refused(/#2 is listed twice/, plan(edit: [{ "issue" => 2, "body" => "a" }], close: [{ "issue" => 2, "reason" => "r" }]))
  end

  def test_drop_and_close_rules_for_jobs
    write_job("003-two", 2, "build")
    assert_plan_refused(/#2 cannot be dropped: its Job is build/, plan(close: [{ "issue" => 2, "reason" => "r", "drop_job" => true }]))
    assert_plan_refused(/#2 cannot be closed: its Job is build/, plan(close: [{ "issue" => 2, "reason" => "r" }]))
    assert_plan_refused(/#4 cannot be dropped: it has no Job/, plan(close: [{ "issue" => 4, "reason" => "r", "drop_job" => true }]))
    assert_plan_refused(/#3 cannot be closed: its Job is handed-over/, plan(close: [{ "issue" => 3, "reason" => "r" }]))
    write_job("004-four", 4, "rejected")
    assert_plan_refused(/#4 needs no drop/, plan(close: [{ "issue" => 4, "reason" => "r", "drop_job" => true }]))
    @gh.issues[5]["state"] = "OPEN"
    assert_plan_refused(/#5 cannot be dropped: its Job is merged/, plan(close: [{ "issue" => 5, "reason" => "r", "drop_job" => true }]))
    assert_plan_refused(/#5 cannot be closed: its Job is merged/, plan(close: [{ "issue" => 5, "reason" => "r" }]))
  end

  def test_closing_a_depended_on_slice_needs_a_repoint
    assert_plan_refused(/#4 depends on a Slice the plan closes/, plan(close: [{ "issue" => 2, "reason" => "r" }]))
    assert_plan_refused(/#4 depends/, plan(close: [{ "issue" => 2, "reason" => "r" }], edit: [{ "issue" => 4, "body" => "x" }]))
    assert_plan_refused(/new Slice \(A\) depends/, plan(add: [{ "title" => "A", "body" => "a", "blocked_by" => ["#2"] }], close: [{ "issue" => 2, "reason" => "r" }]))
    rework(plan(close: [{ "issue" => 2, "reason" => "r" }], edit: [{ "issue" => 4, "blocked_by" => [] }]))
    assert_equal "CLOSED", @gh.issue(2)["state"]
  end

  # The call kinds recorded before the injected failure; nothing may follow them.
  def test_failure_at_each_step_stops_and_reports
    {
      [:create_issue, 2] => [/step 1 \(creating Slice 1\)/, %i[create_issue], /add 0 #6 New A \(created\)/],
      [:attach, 1] => [/step 2 \(attaching Slice 0/, %i[create_issue create_issue], /add 0 #6 New A \(created\)/],
      [:blocked_by, 1] => [/step 2 \(setting blocked-by on Slice 1\)/, %i[create_issue create_issue attach attach], /add 1 #7 New B \(created, attached\)/],
      [:remove_blocked_by, 1] => [/step 3 \(removing blocked-by from #4\)/, %i[create_issue create_issue attach attach blocked_by], /Nothing was deleted, closed or retried/],
      [:close_issue, 1] => [/step 4 \(closing #3\)/, %i[create_issue create_issue attach attach blocked_by remove_blocked_by blocked_by edit_body comment], /Jobs rejected: #3\.\nClosed|Jobs rejected: #3\./],
      [:edit_body, 2] => [/step 5 \(writing the Epic checklist\)/, %i[create_issue create_issue attach attach blocked_by remove_blocked_by blocked_by edit_body comment close_issue], /Closed as not planned: #3/],
      [:labels, 2] => [/step 6 \(adding `garage` to Slice 1\)/, %i[create_issue create_issue attach attach blocked_by remove_blocked_by blocked_by edit_body comment close_issue edit_body labels], /added to new Slices 0 only/]
    }.each do |(kind, nth), (phase, calls, extra)|
      setup_again
      @gh.fail_on(kind, nth)
      error = assert_raises(Garage::Refused) { rework(full_plan) }
      assert_match phase, error.message, kind.to_s
      assert_match extra, error.message, kind.to_s
      assert_match(/Issues that exist:/, error.message)
      assert_equal calls, writes.map(&:first), kind.to_s
    end
  end

  def test_failure_before_any_close_claims_nothing_closed
    @gh.fail_on(:create_issue, 1)
    error = assert_raises(Garage::Refused) { rework(full_plan) }
    assert_match(/Nothing was deleted, closed or retried/, error.message)
    assert_match(/not added to any new Slice/, error.message)
    assert_empty writes
    assert_empty @rejected
  end

  def test_failure_makes_no_later_writes
    @gh.fail_on(:close_issue, 1)
    assert_raises(Garage::Refused) { rework(full_plan) }
    kinds = writes.map(&:first)
    refute_includes kinds, :labels
    assert_equal :comment, kinds.last
  end

  def test_failed_job_runner_stops_before_comment
    failing = ->(*) { raise Garage::Refused, "job: nope" }
    error = assert_raises(Garage::Refused) { rework(plan(close: [{ "issue" => 3, "reason" => "r", "drop_job" => true }]), runner: failing) }
    assert_match(/rejecting the Job of #3/, error.message)
    assert_empty writes
  end

  def setup_again
    @gh = FakeGitHub.new
    @out = StringIO.new
    @rejected = []
    @gh.add_issue(1, title: "Big", body: BODY, labels: ["garage:epic"])
    [[2, "Two"], [3, "Three"], [4, "Four"], [5, "Five"]].each do |n, title|
      @gh.add_issue(n, title: title, body: "Slice #{n}\nDepends on #2\n", labels: ["garage"])
      @gh.parents[n] = 1
    end
    @gh.blockers[4] = [2]
    @gh.issues[5]["state"] = "CLOSED"
    @gh.issues[5]["state_reason"] = "completed"
  end

  def with_shell(runner)
    original = Garage::Shell.method(:run)
    Garage::Shell.define_singleton_method(:run, &runner)
    yield
  ensure
    Garage::Shell.define_singleton_method(:run, original)
  end

  def test_text_reaches_shell_as_single_arguments
    nasty = "He said \"hi\"; $(rm -rf /) `id`\nline two"
    seen = []
    runner = lambda do |*cmd, **opts|
      seen << [cmd, opts]
      Garage::Shell::Result.new(cmd.include?("--jq") ? "42\n" : "", "", nil)
    end
    gh = Garage::GitHub.new(Dir.pwd)
    with_shell(runner) do
      gh.create_issue(nasty, nasty)
      gh.edit_body(1, nasty)
      gh.close_issue(1, "not planned")
      gh.comment("issue", 1, nasty)
      Garage::EpicReworker.new(github: gh, root: @root).instance_variable_get(:@job_runner).call(3, nasty)
    end
    cmds = seen.map(&:first)
    assert_includes cmds[0], "title=#{nasty}"
    assert_includes cmds[0], "body=#{nasty}"
    assert_includes cmds[1], nasty
    assert_equal ["issue", "close", "1", "--reason", "not planned"], cmds[2].last(5)
    assert_equal ["comment", "1", "--body", nasty], cmds[3].last(4)
    reject_cmd, reject_opts = seen.last
    assert_equal [File.join(@root, "garage", "bin", "job"), "reject", "3"], reject_cmd
    assert_equal nasty, reject_opts[:stdin]
    assert_equal @root, reject_opts[:cwd]
  end

  def test_github_remove_blocked_by_and_sub_issues
    seen = []
    runner = lambda do |*cmd, **|
      seen << cmd
      Garage::Shell::Result.new(cmd.include?("--jq") ? "777\n" : '[{"number":2,"title":"T","state":"open","state_reason":null,"extra":1}]', "", nil)
    end
    gh = Garage::GitHub.new(Dir.pwd)
    with_shell(runner) do
      gh.remove_blocked_by(4, [2])
      assert_equal [{ "number" => 2, "title" => "T", "state" => "open", "state_reason" => nil }], gh.sub_issues(1)
    end
    assert_equal ["api", "-X", "DELETE", "repos/{owner}/{repo}/issues/4/dependencies/blocked_by/777"], seen[1].last(4)
    assert_includes seen.last, "repos/{owner}/{repo}/issues/1/sub_issues?per_page=100"
  end

  def test_bin_help_and_arguments
    out, _, status = Open3.capture3(EPIC_BIN, "--help")
    assert status.success?
    assert_match(/epic rework/, out)
    _, err, status = Open3.capture3(EPIC_BIN, "rework")
    refute status.success?
    assert_match(/bad arguments/, err)
  end
end

require_relative "test_helper"

class QueueTest < Minitest::Test
  include ProjectSandbox

  def rows = Garage::Queue.new(@pipeline).rows.map(&:to_a)

  def test_new_issues_fill_the_one_free_slot_and_the_rest_hold
    @gh.add_issue(1, title: "First")
    @gh.add_issue(2, title: "Second")
    @gh.add_issue(3, labels: ["idea"])
    assert_equal [["new", 1, nil, nil, "First"], ["hold", 2, nil, nil, "a job is already running"]], rows
  end

  def test_a_running_job_resumes_and_holds_the_slot
    id = job_at("spec", issue: 1)
    @gh.add_issue(2)
    assert_equal [["resume", 1, id, "spec", "round 0"], ["hold", 2, nil, nil, "a job is already running"]], rows
  end

  def test_a_handed_over_job_waits_until_you_review_it
    @now = Time.utc(2026, 12, 1, 10)
    id = job_at("handed-over")
    assert_equal "wait", rows.first[0]
    @gh.reviews[7] = [{ "id" => 1, "user" => { "login" => "me" }, "state" => "COMMENTED", "body" => "x", "submitted_at" => "2026-12-01T10:05:00Z" }]
    assert_equal ["resume", 1, id, "handed-over", "you reviewed PR #7"], rows.first
  end

  def test_a_needs_info_job_resumes_when_the_author_replies
    id = job_at("intake")
    intake(id, decision: "NEEDS-INFO")
    move(id, "needs-info")
    assert_equal "wait", rows.first[0]
    @gh.issues[1]["comments"] = [
      { "author" => { "login" => "me" }, "body" => "#{Garage::MARKER}\nQuestion?", "createdAt" => "t1" },
      { "author" => { "login" => "me" }, "body" => "Answer.", "createdAt" => "t2" }
    ]
    assert_equal ["resume", 1, id, "needs-info", "the author replied"], rows.first
  end

  def test_an_epic_has_no_row_even_when_labeled_garage
    @gh.add_issue(1, labels: ["garage", "garage:epic"])
    @gh.add_issue(2)
    assert_equal [["new", 2, nil, nil, "Add a thing"]], rows
  end

  def test_a_slice_waits_for_an_open_blocker_and_leaves_the_slot_free
    @gh.add_issue(1, labels: ["idea"])
    @gh.add_issue(2)
    @gh.add_issue(3)
    @gh.blockers[2] = [1]
    assert_equal [["new", 3, nil, nil, "Add a thing"], ["wait", 2, nil, nil, "waiting for #1"]], rows
  end

  def test_a_slice_starts_once_its_blocker_job_is_merged
    id = job_at("handed-over", issue: 1)
    @gh.add_issue(2)
    @gh.blockers[2] = [1]
    assert_includes rows, ["wait", 2, nil, nil, "waiting for #1"]
    @gh.pr_states[7] = "MERGED"
    @gh.issues[1]["state"] = "CLOSED"
    assert_equal "merged", (rows; @pipeline.load(id)["stage"])
    assert_equal [["new", 2, nil, nil, "Add a thing"]], rows
  end

  def test_a_blocker_closed_as_completed_unblocks_but_not_planned_does_not
    @gh.add_issue(1, labels: ["idea"])
    @gh.add_issue(2)
    @gh.blockers[2] = [1]
    @gh.issues[1]["state"] = "CLOSED"
    @gh.issues[1]["state_reason"] = "not_planned"
    assert_equal [["wait", 2, nil, nil, "waiting for #1"]], rows
    @gh.issues[1]["state_reason"] = "completed"
    assert_equal [["new", 2, nil, nil, "Add a thing"]], rows
  end

  def test_a_slice_depends_on_a_blocker_that_needs_a_human
    id = job_at("build", issue: 1)
    build(id, status: "BLOCKED")
    move(id, "needs-human")
    @gh.add_issue(2)
    @gh.blockers[2] = [1]
    assert_includes rows, ["wait", 2, nil, nil, "depends on #1, which needs a human"]
    @pipeline.reject(@pipeline.load(id), "no")
    assert_includes rows, ["wait", 2, nil, nil, "depends on #1, which needs a human"]
  end

  def test_the_lowest_numbered_unfinished_blocker_is_named
    @gh.add_issue(1, labels: ["idea"])
    @gh.add_issue(2, labels: ["idea"])
    @gh.add_issue(3)
    @gh.blockers[3] = [2, 1]
    @gh.issues[1]["state"] = "CLOSED"
    @gh.issues[1]["state_reason"] = "completed"
    assert_equal [["wait", 3, nil, nil, "waiting for #2"]], rows
    @gh.issues[1]["state_reason"] = "not_planned"
    assert_equal [["wait", 3, nil, nil, "waiting for #1"]], rows
  end

  def test_a_depends_on_line_does_not_block
    @gh.add_issue(9, labels: ["idea"])
    @gh.add_issue(2, body: "Depends on #9")
    assert_equal [["new", 2, nil, nil, "Add a thing"]], rows
  end

  def test_a_merged_pr_finishes_its_job
    id = job_at("handed-over")
    @gh.pr_states[7] = "MERGED"
    @gh.issues[1]["state"] = "CLOSED"
    assert_empty rows
    assert_equal "merged", @pipeline.load(id)["stage"]
  end
end

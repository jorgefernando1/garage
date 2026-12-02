require_relative "test_helper"

class QueueTest < Minitest::Test
  include ProjectSandbox

  def rows = Factory::Queue.new(@pipeline).rows.map(&:to_a)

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
      { "author" => { "login" => "me" }, "body" => "#{Factory::MARKER}\nQuestion?", "createdAt" => "t1" },
      { "author" => { "login" => "me" }, "body" => "Answer.", "createdAt" => "t2" }
    ]
    assert_equal ["resume", 1, id, "needs-info", "the author replied"], rows.first
  end

  def test_a_merged_pr_finishes_its_job
    id = job_at("handed-over")
    @gh.pr_states[7] = "MERGED"
    @gh.issues[1]["state"] = "CLOSED"
    assert_empty rows
    assert_equal "merged", @pipeline.load(id)["stage"]
  end
end

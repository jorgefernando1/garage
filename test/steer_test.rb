require "minitest/autorun"
require "tmpdir"
require_relative "../kit/garage/lib/garage/config"
require_relative "../kit/garage/lib/garage/github"
require_relative "../kit/garage/lib/garage/pipeline"

# Stands in for Garage::GitHub. Records every write the pipeline makes.
class SteerFakeGitHub
  attr_reader :operator, :comments_posted, :bodies_edited, :labels_edited

  def initialize(issues:, operator: "carol")
    @issues = issues
    @operator = operator
    @comments_posted = []
    @bodies_edited = []
    @labels_edited = []
  end

  def issue(number) = @issues.fetch(number)
  def parent(_number) = nil
  def comment(kind, number, body) = @comments_posted << [kind, number, body]
  def edit_body(number, body) = @bodies_edited << [number, body]
  def edit_labels(kind, number, add: [], remove: []) = @labels_edited << [kind, number, add, remove]
end

class SteerTest < Minitest::Test
  AUTHOR = "carol".freeze
  BOT = "garage-bot".freeze
  ORIGINAL = "Original body".freeze
  FOOTER = "Earlier versions of this issue are in garage/jobs/%s/.".freeze

  def setup
    @root = Dir.mktmpdir
    @github = SteerFakeGitHub.new(issues: { 7 => issue_json(7), 8 => issue_json(8) })
    @pipe = Garage::Pipeline.new(root: @root, github: @github, config: config)
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  def config
    Garage::Config.deep_merge(Garage::Config::DEFAULTS, "bot" => BOT, "operators" => [AUTHOR])
  end

  def issue_json(number, comments: [], body: ORIGINAL)
    { "number" => number, "title" => "Test #{number}", "body" => body, "author" => { "login" => AUTHOR },
      "labels" => [{ "name" => "garage" }], "state" => "OPEN", "url" => "https://example.test/#{number}",
      "comments" => comments }
  end

  def comment(login, body, at = "2026-01-01T00:00:00Z")
    { "author" => { "login" => login }, "body" => body, "createdAt" => at }
  end

  def job_dir(job) = @pipe.job_dir(job["id"])

  def write_intake(job, decision, risk: "low", surfaces: "none")
    File.write(File.join(job_dir(job), "intake.md"),
               "DECISION: #{decision}\nRISK: #{risk}\nSURFACES: #{surfaces}\nRESCOPED: no\n\n## Summary\n- test\n")
  end

  # A job created from issue 7 and moved to needs-info through intake.
  def needs_info_job
    job = @pipe.create(7)
    write_intake(job, "NEEDS-INFO")
    job = @pipe.sync(job)
    job = @pipe.save(@pipe.advance(job, "needs-info"))
    @github.comments_posted.clear
    job
  end

  def reload(job) = @pipe.load(job["id"])

  def assert_refused(key, &block)
    error = assert_raises(Garage::Refused, &block)
    assert_includes error.message, key
  end

  # ---- feedback on needs-info -----------------------------------------------

  def test_feedback_on_needs_info_posts_one_feedback_comment_and_moves_to_intake
    job = needs_info_job
    returned = @pipe.save(@pipe.feedback(@pipe.sync(job), text: "use the v2 API"))
    assert_equal 1, @github.comments_posted.size
    kind, number, body = @github.comments_posted.first
    assert_equal ["issue", 7], [kind, number]
    assert body.start_with?("<!-- garage-feedback -->")
    refute body.start_with?("<!-- garage -->")
    assert_includes body, "use the v2 API"
    assert_equal "intake", returned["stage"]
    assert_equal "intake", reload(job)["stage"]
    assert_empty Dir.glob(File.join(job_dir(job), "feedback-*.md"))
  end

  def test_feedback_on_needs_info_with_empty_text_is_refused_and_posts_nothing
    job = needs_info_job
    assert_refused("no feedback given") { @pipe.feedback(@pipe.sync(job), text: "  \n") }
    assert_empty @github.comments_posted
    assert_equal "needs-info", reload(job)["stage"]
  end

  def test_feedback_on_needs_info_refused_when_another_job_holds_the_slot_and_posts_nothing
    job = needs_info_job
    busy = @pipe.create(8)
    busy["stage"] = "build"
    @pipe.save(busy)
    assert_refused("a job is already running") { @pipe.feedback(@pipe.sync(job), text: "use v2") }
    assert_empty @github.comments_posted
    assert_equal "needs-info", reload(job)["stage"]
  end

  def test_feedback_on_handed_over_and_needs_human_keeps_writing_feedback_files
    %w[handed-over needs-human].each do |stage|
      job = @pipe.create(7)
      job["stage"] = stage
      @pipe.save(job)
      returned = @pipe.feedback(@pipe.sync(job), text: "more work")
      assert_equal "build", returned["stage"], stage
      assert_equal 1, returned["feedback_used"], stage
      assert File.exist?(File.join(job_dir(job), "feedback-1.md")), stage
      assert_empty @github.comments_posted
      FileUtils.rm_rf(job_dir(job))
      @github.labels_edited.clear
    end
  end

  def test_feedback_refused_for_other_stages_and_names_all_three
    job = @pipe.create(7)
    job["stage"] = "build"
    @pipe.save(job)
    assert_refused("handed-over, needs-human or needs-info") { @pipe.feedback(job, text: "x") }
  end

  def test_from_pr_is_refused_for_needs_info_and_needs_human
    job = needs_info_job
    assert_refused("--from-pr works only for handed-over") { @pipe.feedback(@pipe.sync(job), from_pr: true) }
    assert_empty @github.comments_posted
  end

  # ---- feedback markers in issue.md -------------------------------------------

  def test_write_issue_md_shows_bot_feedback_as_operator_feedback_without_marker
    comments = [comment(BOT, "<!-- garage-feedback -->\nuse the v2 API", "2026-01-02T00:00:00Z")]
    @github = SteerFakeGitHub.new(issues: { 7 => issue_json(7, comments: comments) })
    @pipe = Garage::Pipeline.new(root: @root, github: @github, config: config)
    job = @pipe.create(7)
    md = File.read(File.join(job_dir(job), "issue.md"))
    assert_includes md, "### Operator feedback via /garage, 2026-01-02T00:00:00Z\n\n> use the v2 API"
    refute_includes md, "garage-feedback"
  end

  def test_write_issue_md_excludes_bot_comments_without_a_marker
    comments = [comment(BOT, "plain bot text", "2026-01-02T00:00:00Z")]
    @github = SteerFakeGitHub.new(issues: { 7 => issue_json(7, comments: comments) })
    @pipe = Garage::Pipeline.new(root: @root, github: @github, config: config)
    job = @pipe.create(7)
    md = File.read(File.join(job_dir(job), "issue.md"))
    refute_includes md, "plain bot text"
    refute_includes md, "## Comments"
  end

  # ---- issue-v1.md ------------------------------------------------------------

  def test_create_saves_the_original_body_as_issue_v1
    job = @pipe.create(7)
    assert_equal ORIGINAL, File.read(File.join(job_dir(job), "issue-v1.md"))
  end

  def test_leave_needs_info_writes_missing_issue_v1_and_renames_intake
    job = needs_info_job
    File.delete(File.join(job_dir(job), "issue-v1.md"))
    write_intake(job, "NEEDS-INFO")
    @pipe.advance(@pipe.sync(reload(job)), "intake")
    assert_equal ORIGINAL, File.read(File.join(job_dir(job), "issue-v1.md"))
    assert File.exist?(File.join(job_dir(job), "intake-1.md"))
    refute File.exist?(File.join(job_dir(job), "intake.md"))
  end

  # ---- reshaping on ACCEPT ----------------------------------------------------

  def accept_to_spec(job)
    write_intake(job, "ACCEPT")
    job = @pipe.sync(reload(job))
    git_calls = []
    @pipe.define_singleton_method(:main_git) { |*args, **_opts| git_calls << args; Garage::Shell::Result.new("", "", nil) }
    [@pipe.save(@pipe.advance(job, "spec")), git_calls]
  end

  def test_first_pass_accept_does_not_touch_the_issue_body
    job = @pipe.create(7)
    advanced, git_calls = accept_to_spec(job)
    assert_equal "spec", advanced["stage"]
    assert_equal 2, git_calls.size
    assert_empty @github.bodies_edited
  end

  def test_accept_after_a_rework_replaces_the_body_with_the_latest_version
    job = @pipe.create(7)
    File.write(File.join(job_dir(job), "intake-1.md"), "old questions\n")
    reshaped = "# Reshaped\n\nNew body.\n"
    File.write(File.join(job_dir(job), "issue-v2.md"), reshaped)
    accept_to_spec(job)
    assert_equal 1, @github.bodies_edited.size
    number, body = @github.bodies_edited.first
    assert_equal 7, number
    assert_equal reshaped.rstrip + "\n\n" + format(FOOTER, job["id"]), body
    assert_equal format(FOOTER, job["id"]), body.lines.last.strip
  end

  def test_accept_after_a_rework_refuses_without_a_newer_version_and_posts_nothing
    job = @pipe.create(7)
    File.write(File.join(job_dir(job), "intake-1.md"), "old questions\n")
    assert_refused("no issue-v2.md or later") { accept_to_spec(job) }
    assert_empty @github.bodies_edited
    assert_empty @github.comments_posted
    assert_equal "intake", reload(job)["stage"]
  end

  # ---- GitHub#edit_body ---------------------------------------------------------

  def test_edit_body_passes_the_body_as_one_argument_after_body
    github = Garage::GitHub.new(@root)
    captured = nil
    github.define_singleton_method(:gh) { |*args| captured = args; "" }
    body = "line one\n\n$(rm -rf) `x` \"quoted\""
    github.edit_body(7, body)
    assert_equal ["issue", "edit", "7", "--body", body], captured
  end
end

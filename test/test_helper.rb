require "minitest/autorun"
require "tmpdir"
require "fileutils"
require "json"
require_relative "../kit/garage/lib/garage"

ENV["GIT_AUTHOR_NAME"] = ENV["GIT_COMMITTER_NAME"] = "Garage Test"
ENV["GIT_AUTHOR_EMAIL"] = ENV["GIT_COMMITTER_EMAIL"] = "garage@example.test"
ENV["GIT_CONFIG_GLOBAL"] = File::NULL
ENV["GIT_CONFIG_NOSYSTEM"] = "1"

# GitHub as the scripts see it, in memory.
class FakeGitHub
  attr_accessor :issues, :prs, :pr_states, :drafts, :reviews, :comments_by_review, :blockers, :parents
  attr_reader :calls

  def initialize
    @issues = {}
    @prs = {}
    @pr_states = {}
    @drafts = {}
    @reviews = {}
    @comments_by_review = {}
    @blockers = {}
    @parents = {}
    @calls = []
    @failures = {}
    @counts = Hash.new(0)
  end

  def check_failure(kind)
    @counts[kind] += 1
    raise Garage::Refused, "gh failed (#{kind} ##{@counts[kind]})" if @failures[kind] == @counts[kind]
  end

  def operator = "me"

  def add_issue(number, title: "Add a thing", body: "Please add it.", labels: ["garage"], author: "me", comments: [])
    @issues[number] = {
      "number" => number, "title" => title, "body" => body, "author" => { "login" => author },
      "labels" => labels.map { |l| { "name" => l } }, "state" => "OPEN",
      "url" => "https://github.com/me/app/issues/#{number}", "comments" => comments
    }
  end

  def label_names(number) = @issues[number]["labels"].map { |l| l["name"] }
  def issue(number) = @issues.fetch(number)

  def queued_issues(label)
    @issues.values.select { |i| i["state"] == "OPEN" && label_names(i["number"]).include?(label) }
           .map { |i| { "number" => i["number"], "title" => i["title"], "labels" => i["labels"] } }
  end

  def blocked_by(number)
    @blockers.fetch(number, []).map do |b|
      { "number" => b, "state" => @issues[b]["state"].downcase, "state_reason" => @issues[b]["state_reason"] }
    end
  end

  def parent(number) = @parents[number]

  def comment(kind, number, body)
    @calls << [:comment, kind, number, body]
  end

  # Make the nth call (1-based) of a kind (:create_issue, :edit_body, :attach, :blocked_by, :labels, :sub_issues, :remove_blocked_by, :close_issue) raise.
  def fail_on(kind, nth)
    @failures[kind] = nth
  end

  def create_issue(title, body, labels: [])
    check_failure(:create_issue)
    number = (@issues.keys.max || 0) + 1
    @calls << [:create_issue, number, title, body, labels]
    add_issue(number, title: title, body: body, labels: labels)
    number
  end

  def edit_body(number, body)
    check_failure(:edit_body)
    @calls << [:edit_body, number, body]
    @issues[number]["body"] = body
  end

  def edit_title(number, title)
    check_failure(:edit_title)
    @calls << [:edit_title, number, title]
    @issues[number]["title"] = title
  end

  def add_sub_issue(parent, child)
    check_failure(:attach)
    @calls << [:attach, parent, child]
    @parents[child] = parent
  end

  def set_blocked_by(number, blockers)
    check_failure(:blocked_by)
    @calls << [:blocked_by, number, blockers]
    @blockers[number] = @blockers.fetch(number, []) + blockers
  end

  def remove_blocked_by(number, blockers)
    check_failure(:remove_blocked_by)
    @calls << [:remove_blocked_by, number, blockers]
    @blockers[number] = @blockers.fetch(number, []) - blockers
  end

  def close_issue(number, reason)
    check_failure(:close_issue)
    @calls << [:close_issue, number, reason]
    @issues[number]["state"] = "CLOSED"
    @issues[number]["state_reason"] = reason.tr(" ", "_")
  end

  def sub_issues(epic)
    check_failure(:sub_issues)
    @parents.select { |_, p| p == epic }.keys.sort.map do |n|
      i = @issues[n]
      { "number" => n, "title" => i["title"], "state" => i["state"].downcase, "state_reason" => i["state_reason"] }
    end
  end

  def edit_labels(kind, number, add: [], remove: [])
    check_failure(:labels)
    @calls << [:labels, kind, number, add, remove]
    labels = (label_names(number) + add - remove).uniq
    @issues[number]["labels"] = labels.map { |l| { "name" => l } }
  end

  def open_prs_for(branch) = @prs.fetch(branch, [])
  def pr_state(number) = @pr_states.fetch(number, "OPEN")
  def pr_draft?(number) = @drafts.fetch(number, true)

  def pr_ready(number, undo: false)
    @calls << [:pr_ready, number, undo]
    @drafts[number] = undo
  end

  def pr_close(number)
    @calls << [:pr_close, number]
    @pr_states[number] = "CLOSED"
  end

  def pr_reviews(number) = @reviews.fetch(number, [])
  def review_comments(_number, review_id) = @comments_by_review.fetch(review_id, [])

  def comments_on(kind, number)
    @calls.select { |c| c[0] == :comment && c[1] == kind && c[2] == number }.map { |c| c[3] }
  end
end

# A Project with an origin, in a temp dir, and helpers that play the agents' parts.
module ProjectSandbox
  def setup
    @tmp = Dir.mktmpdir("garage-test")
    @origin = File.join(@tmp, "origin.git")
    @root = File.join(@tmp, "project")
    sh("git", "init", "--bare", "-b", "main", @origin, cwd: @tmp)
    sh("git", "clone", @origin, @root, cwd: @tmp)
    FileUtils.mkdir_p(File.join(@root, "garage"))
    File.write(File.join(@root, "README.md"), "app\n")
    File.write(File.join(@root, "garage", "checks.sh"), "#!/usr/bin/env bash\nset -euo pipefail\ntest ! -e FAIL\necho checks ok\n")
    File.write(File.join(@root, "garage", "config.json"), "{}\n")
    File.write(File.join(@root, ".gitignore"), "/garage/jobs/\n/.worktrees/\n")
    sh("git", "add", ".", cwd: @root)
    sh("git", "commit", "-qm", "init", cwd: @root)
    sh("git", "push", "-q", "origin", "main", cwd: @root)
    @gh = FakeGitHub.new
    @times = []
    @pipeline = Garage::Pipeline.new(root: @root, github: @gh, clock: -> { @now || Time.now.utc })
  end

  def teardown
    FileUtils.rm_rf(@tmp)
  end

  def sh(*cmd, cwd:) = Garage::Shell.run(*cmd, cwd: cwd).out

  def job(id) = @pipeline.sync(@pipeline.load(id))

  def move(id, stage)
    @pipeline.save(@pipeline.sync(@pipeline.advance(job(id), stage)))
  end

  def write(id, name, text)
    path = File.join(@pipeline.job_dir(id), name)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, text)
  end

  def intake(id, decision: "ACCEPT", risk: "low", surfaces: "none")
    write(id, "intake.md", "DECISION: #{decision}\nRISK: #{risk}\nSURFACES: #{surfaces}\nRESCOPED: no\n\n## Summary\n- ok\n\n## Scope\nBuild it.\n")
  end

  # Plays the builder: commit in the worktree, push, open the PR on round 1.
  def build(id, file: "feature.rb", content: "puts 1\n", pr: 7, status: "READY")
    j = @pipeline.load(id)
    File.write(File.join(j["worktree"], file), content)
    sh("git", "add", file, cwd: j["worktree"])
    sh("git", "commit", "-qm", "Build #{file}", cwd: j["worktree"])
    sh("git", "push", "-q", "origin", j["branch"], cwd: j["worktree"])
    @gh.prs[j["branch"]] ||= [{ "number" => pr, "url" => "https://github.com/me/app/pull/#{pr}" }]
    write(id, "build.md", "STATUS: #{status}\n\n# Build\n\n## Summary\n- built #{file}\n\n## Blocked\nA decision.\n")
  end

  def review(id, round, verdicts)
    verdicts.each { |r, v| write(id, "round-#{round}/review-#{r}.md", "VERDICT: #{v}\n\n## Summary\n- ok\n") }
  end

  def gate(id) = Garage::Gate.new(root: @root).run(id)

  # A job from a fresh issue up to `stage`.
  def job_at(stage, issue: 1, risk: "low", surfaces: "none")
    @gh.add_issue(issue)
    id = @pipeline.create(issue)["id"]
    return id if stage == "intake"
    intake(id, risk: risk, surfaces: surfaces)
    move(id, "spec")
    return id if stage == "spec"
    write(id, "spec.md", "# Spec\n")
    move(id, "build")
    return id if stage == "build"
    build(id)
    move(id, "gate")
    return id if stage == "gate"
    gate(id)
    move(id, "review")
    return id if stage == "review"
    review(id, 1, "code" => "PASS")
    move(id, "handed-over")
    id
  end

  def assert_refused(pattern, &block)
    error = assert_raises(Garage::Refused, &block)
    assert_match pattern, error.message
  end
end

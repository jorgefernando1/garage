require_relative "test_helper"
require_relative "../lib/dev"

class DevTest < Minitest::Test
  REPO = File.expand_path("..", __dir__)

  def setup
    @tmp = Dir.mktmpdir("garage-dev")
    @kit = File.join(@tmp, "kit-copy")
    FileUtils.mkdir_p(@kit)
    %w[kit project dummy lib].each { |d| FileUtils.cp_r(File.join(REPO, d), @kit) }
    @dummy = File.join(@tmp, "garage-dummy")
    Kit::Dev.init(kit_root: @kit, dummy: @dummy)
  end

  def teardown
    FileUtils.rm_rf(@tmp)
  end

  def dev(name = "001_feature") = Kit::Dev.new(kit_root: @kit, dummy: @dummy, name: name)
  def sh(*cmd, cwd:) = Garage::Shell.run(*cmd, cwd: cwd).out
  def origin = "#{@dummy}-origin.git"
  def installed(name = "001_feature") = File.join(@dummy, "installations", name)
  def config(name = "001_feature") = JSON.parse(File.read(File.join(installed(name), "garage", "config.json")))
  def commits(name = "001_feature") = sh("git", "rev-list", "--count", name, cwd: @dummy).to_i

  def test_creates_an_installation_on_its_own_branch
    dev.refresh
    path = installed
    assert File.exist?(File.join(path, ".claude/skills/garage/SKILL.md"))
    assert File.exist?(File.join(path, "calculator.rb"))
    assert_includes File.read(File.join(path, "garage/checks.sh")), "_test.rb"
    assert_includes File.read(File.join(path, "garage/project.md")), "Calculator"
    assert_equal "001_feature", sh("git", "branch", "--show-current", cwd: path).strip
    assert_includes sh("git", "branch", "--list", "001_feature", cwd: origin), "001_feature"
    assert_equal "", sh("git", "status", "--porcelain", cwd: path)
  end

  def test_config_is_isolated_and_has_no_identity
    dev.refresh
    c = config
    assert_equal "001_feature", c["base_branch"]
    assert_equal "001_feature:garage", c.dig("labels", "queue")
    assert_equal "001_feature:garage:review-me", c.dig("labels", "review_me")
    assert_nil c["bot"]
    assert_nil c["operators"]
    assert_equal "garage-dummy@example.invalid", sh("git", "config", "user.email", cwd: installed).strip
  end

  def test_installations_do_not_share_labels_or_branches
    dev.refresh
    dev("002_fix").refresh
    assert_empty config.fetch("labels").values & config("002_fix").fetch("labels").values
    assert_equal %w[001_feature 002_fix], Kit::Dev.installations(@dummy)
  end

  def test_refresh_without_changes_adds_no_commit
    dev.refresh
    before = commits
    again = dev
    again.refresh
    assert_equal before, commits
    assert_includes again.log.join("\n"), "Nothing changed"
  end

  def test_refresh_carries_a_kit_change_over
    dev.refresh
    skill = File.join(@kit, "kit/.claude/skills/garage/SKILL.md")
    File.write(skill, File.read(skill) + "\nA new line.\n")
    dev.refresh
    assert_includes File.read(File.join(installed, ".claude/skills/garage/SKILL.md")), "A new line."
    assert_match(/Update Kit to/, sh("git", "log", "-1", "--format=%s", cwd: installed))
    assert_equal sh("git", "rev-parse", "001_feature", cwd: @dummy), sh("git", "rev-parse", "001_feature", cwd: origin)
  end

  def test_refuses_when_the_installation_was_edited_directly
    dev.refresh
    file = File.join(installed, ".claude/agents/builder.md")
    File.write(file, "edited in the wrong place\n")
    error = assert_raises(Garage::Refused) { dev.refresh }
    assert_match(/builder\.md/, error.message)
    assert_equal "edited in the wrong place\n", File.read(file)
  end

  def test_scenario_offline_and_unknown
    dev.refresh
    d = dev
    d.scenario("happy-path")
    assert_includes d.log.join, "001_feature:garage"
    assert_raises(Garage::Refused) { dev.scenario("nope") }
  end

  def test_clean_removes_the_installation_everywhere
    dev.refresh
    d = dev
    d.clean
    refute File.exist?(installed)
    assert_equal "", sh("git", "branch", "--list", "001_feature", cwd: @dummy).strip
    assert_equal "", sh("git", "branch", "--list", "001_feature", cwd: origin).strip
    assert_empty Kit::Dev.installations(@dummy)
  end

  def test_needs_the_dummy_repo
    d = Kit::Dev.new(kit_root: @kit, dummy: File.join(@tmp, "missing"), name: "x")
    assert_raises(Garage::Refused) { d.refresh }
  end

  def test_slug
    assert_equal "feat-dev-dummy", Kit::Dev.slug("feat/dev-dummy")
  end

  # GitHub as `gh` sees the dummy: issues are numbered as they are filed.
  class FakeGh
    attr_reader :calls, :issues

    def initialize(name) = (@name, @calls, @issues = name, [], [])

    def call(*args)
      @calls << args
      case args.first(2)
      when %w[repo view] then JSON.generate("nameWithOwner" => "me/dummy", "defaultBranchRef" => { "name" => "master" }, "viewerPermission" => "ADMIN")
      when %w[issue create]
        @issues << args[args.index("--title") + 1]
        "https://github.com/me/dummy/issues/#{@issues.size}\n"
      when %w[issue list], %w[pr list] then "[]"
      else ""
      end
    end
  end

  # Stands in for the headless Claude session: records the prompt and leaves a Job at `stages[n]`.
  def runner(stages, seen = [])
    lambda do |dir, prompt|
      seen << prompt
      n = prompt[/\d+/].to_i
      id = format("%03d-job", n)
      FileUtils.mkdir_p(File.join(dir, "garage", "jobs", id))
      File.write(File.join(dir, "garage", "jobs", id, "intake.md"), "ACCEPT\n")
      File.write(File.join(dir, "garage", "jobs", id, "job.json"), JSON.generate(
        "id" => id, "issue" => n, "stage" => stages.fetch(n), "issue_url" => "https://github.com/me/dummy/issues/#{n}", "pr_url" => nil
      ))
      ["done", true]
    end
  end

  def verifier(stages, scenarios: nil, seen: [], gh: FakeGh.new("001_feature"))
    config = Kit::DevConfig::DEFAULTS.merge("verify" => { "scenarios" => scenarios || [], "timeout_minutes" => 1, "claude_args" => [] })
    [Kit::Dev.new(kit_root: @kit, dummy: @dummy, name: "001_feature", gh: gh, runner: runner(stages, seen), config: config), gh]
  end

  def test_verify_runs_each_scenario_and_checks_where_the_job_ended
    seen = []
    d, gh = verifier({ 1 => "handed-over", 2 => "rejected" }, scenarios: %w[happy-path reject], seen: seen)
    results = d.verify
    assert_equal ["/garage run 1", "/garage run 2"], seen
    assert_equal ["Add a power method to the Calculator", "Add a web UI for the Calculator"], gh.issues
    assert results.all?(&:ok?)
    assert_includes gh.calls, ["label", "delete", "001_feature:garage", "--yes"]
    assert_includes gh.calls, ["issue", "close", "2"], "a rejected Job's issue has lost its label but is still closed"
    assert_includes d.log.join("\n"), "PASS happy-path"
    assert_includes File.read(File.join(@kit, "tmp", "verify", "001_feature.md")), "| reject | rejected | rejected | pass |"
    refute File.exist?(installed), "a passing verify cleans up"
  end

  def test_verify_reports_a_mismatch_and_keeps_the_installation
    d, = verifier({ 1 => "needs-human" })
    results = d.verify(["happy-path"])
    refute results.first.ok?
    assert_includes d.log.join("\n"), "FAIL happy-path: expected handed-over, ended needs-human"
    assert File.exist?(installed)
    assert_includes File.read(File.join(@kit, "tmp", "verify", "001_feature.md")), "FAIL"
  end

  def test_verify_refuses_a_scenario_without_an_expectation
    d, = verifier({})
    error = assert_raises(Garage::Refused) { d.verify(["review-changes"]) }
    assert_match(/expect/, error.message)
  end

  def test_verify_without_github_is_refused
    error = assert_raises(Garage::Refused) { dev.verify(["happy-path"]) }
    assert_match(/GitHub/, error.message)
  end

  def test_a_job_that_was_never_created_fails_the_scenario
    d, = verifier({})
    d.instance_variable_set(:@runner, ->(_dir, _prompt) { ["nothing happened", true] })
    result = d.verify(["reject"]).first
    refute result.ok?
    assert_nil result.stage
  end

  def test_installation_config_from_dev_json_is_applied
    config = Kit::DevConfig::DEFAULTS.merge("installation_config" => { "models" => { "builder" => "haiku" } })
    Kit::Dev.new(kit_root: @kit, dummy: @dummy, name: "001_feature", config: config).refresh
    assert_equal "haiku", config("001_feature").dig("models", "builder")
    assert_equal "sonnet", config("001_feature").dig("models", "intake")
    assert_equal "001_feature", config("001_feature")["base_branch"]
  end

  def test_the_dummy_is_cloned_from_the_configured_remote_when_missing
    dummy = File.join(@tmp, "fresh")
    cfg = Kit::DevConfig::DEFAULTS.merge("dummy_remote" => origin)
    d = Kit::Dev.new(kit_root: @kit, dummy: dummy, name: "001_feature", config: cfg)
    d.refresh
    assert File.exist?(File.join(dummy, "installations", "001_feature", "garage", ".kit-version"))
    assert_includes d.log.join("\n"), "Cloned"
  end
end

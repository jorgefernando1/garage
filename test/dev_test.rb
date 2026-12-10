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

  def test_the_commit_message_names_the_kit_version
    dev.refresh
    assert_equal "Install the Kit (v#{Kit::VERSION})", sh("git", "log", "-1", "--format=%s", cwd: installed).strip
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
end

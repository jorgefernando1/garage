require_relative "test_helper"
require_relative "../lib/installer"

class InstallerTest < Minitest::Test
  KIT = File.expand_path("..", __dir__)

  def setup
    @tmp = Dir.mktmpdir("garage-install")
    @project = File.join(@tmp, "app")
    Dir.mkdir(@project)
    Garage::Shell.run("git", "init", "-q", "-b", "trunk", cwd: @project)
    File.write(File.join(@project, ".gitignore"), "/node_modules/")
    @gh_calls = []
    @permission = "ADMIN"
  end

  def teardown
    FileUtils.rm_rf(@tmp)
  end

  def gh
    lambda do |*args|
      @gh_calls << args
      next "" unless args[0] == "repo"
      JSON.generate("nameWithOwner" => "me/app", "defaultBranchRef" => { "name" => "trunk" }, "viewerPermission" => @permission)
    end
  end

  def installer = Kit::Installer.new(kit_root: KIT, project: @project, gh: gh)
  def read(f) = File.read(File.join(@project, f))
  def exist?(f) = File.exist?(File.join(@project, f))

  def test_install_copies_kit_and_project_files
    installer.install
    assert exist?(".claude/skills/garage/SKILL.md")
    assert exist?(".claude/skills/garage/rough-idea.md")
    refute exist?(".claude/skills/idea")
    assert exist?(".claude/agents/builder.md")
    assert File.executable?(File.join(@project, "garage/bin/job"))
    assert File.executable?(File.join(@project, "garage/checks.sh"))
    assert exist?("garage/project.md")
    assert_equal "trunk", JSON.parse(read("garage/config.json"))["base_branch"]
    assert_equal "/node_modules/\n/garage/jobs/\n/.worktrees/\n", read(".gitignore")
    assert_includes JSON.parse(read("garage/.kit-version"))["files"], "garage/bin/job"
    assert_equal %w[files version], JSON.parse(read("garage/.kit-version")).keys.sort
    assert_equal Kit::VERSION, JSON.parse(read("garage/.kit-version"))["version"]
    labels = @gh_calls.select { |a| a[0] == "label" }.map { |a| a[2] }
    assert_equal %w[garage idea garage:rough-idea garage:needs-info garage:needs-human garage:review-me], labels
  end

  def test_install_writes_config_overrides_and_creates_those_labels
    Kit::Installer.new(kit_root: KIT, project: @project, gh: gh,
                       overrides: { "base_branch" => "dev-1", "labels" => { "queue" => "dev-1:garage" } }).install
    config = JSON.parse(read("garage/config.json"))
    assert_equal "dev-1", config["base_branch"]
    assert_equal "dev-1:garage", config.dig("labels", "queue")
    assert_equal "garage:review-me", config.dig("labels", "review_me")
    created = @gh_calls.select { |a| a[0] == "label" }.map { |a| a[2] }
    assert_includes created, "dev-1:garage"
    refute_includes created, "garage"
  end

  def test_install_refuses_to_overwrite
    FileUtils.mkdir_p(File.join(@project, "garage"))
    File.write(File.join(@project, "garage/checks.sh"), "mine")
    error = assert_raises(Garage::Refused) { installer.install }
    assert_match %r{already exist.*garage/checks\.sh}m, error.message
    assert_equal "mine", read("garage/checks.sh")
  end

  def test_install_needs_write_access
    @permission = "READ"
    assert_raises(Garage::Refused) { installer.install }
  end

  def test_update_overwrites_kit_files_and_keeps_project_files
    installer.install
    File.write(File.join(@project, ".claude/agents/builder.md"), "tailored")
    File.write(File.join(@project, "garage/checks.sh"), "my checks")
    File.write(File.join(@project, "garage/project.md"), "my notes")
    File.write(File.join(@project, "garage/config.json"), JSON.generate("base_branch" => "trunk", "max_rounds" => 5))
    File.write(File.join(@project, "garage/bin/retired"), "old")
    version = JSON.parse(read("garage/.kit-version"))
    version["files"] << "garage/bin/retired"
    File.write(File.join(@project, "garage/.kit-version"), JSON.generate(version))

    u = installer
    u.update
    refute_equal "tailored", read(".claude/agents/builder.md")
    assert_equal "my checks", read("garage/checks.sh")
    assert_equal "my notes", read("garage/project.md")
    config = JSON.parse(read("garage/config.json"))
    assert_equal [5, "trunk", "sonnet"], [config["max_rounds"], config["base_branch"], config["models"]["intake"]]
    refute exist?("garage/bin/retired")
    assert(u.log.any? { |l| l.include?("garage/config.json: labels") })
  end

  def test_a_fresh_install_enables_the_default_reviewers
    installer.install
    reviewers = JSON.parse(read("garage/config.json"))["reviewers"]
    assert_equal [true, true, false, false, false], %w[code security adversarial ux ui].map { |r| reviewers[r]["enabled"] }
  end

  def test_update_adds_a_missing_reviewer_disabled_and_keeps_existing_ones
    installer.install
    code = { "when" => "always", "models" => { "low" => "haiku" } }
    File.write(File.join(@project, "garage/config.json"), JSON.generate("reviewers" => { "code" => code }))
    u = installer
    u.update
    reviewers = JSON.parse(read("garage/config.json"))["reviewers"]
    assert_equal code, reviewers["code"]
    assert_equal false, reviewers["security"]["enabled"]
    assert_equal false, reviewers["adversarial"]["enabled"]
    assert(u.log.any? { |l| l.include?("reviewers.security") })
    assert(u.log.any? { |l| l.include?("reviewers.adversarial") })
    assert_equal [false, false], [reviewers["ux"]["enabled"], reviewers["ui"]["enabled"]]
    assert(u.log.any? { |l| l.include?("reviewers.ux") })
    assert(u.log.any? { |l| l.include?("reviewers.ui") })
  end

  def set_recorded(**changes)
    version = JSON.parse(read("garage/.kit-version"))
    version.delete("version") if changes.delete(:drop)
    File.write(File.join(@project, "garage/.kit-version"), JSON.generate(version.merge(changes.transform_keys(&:to_s))))
  end

  def test_update_records_only_the_version_and_files
    installer.install
    installer.update
    recorded = JSON.parse(read("garage/.kit-version"))
    assert_equal %w[files version], recorded.keys.sort
    assert_equal Kit::VERSION, recorded["version"]
  end

  def test_update_refuses_a_downgrade_and_changes_nothing
    installer.install
    set_recorded(version: "99.0.0")
    File.write(File.join(@project, ".claude/agents/builder.md"), "tailored")
    error = assert_raises(Garage::Refused) { installer.update }
    assert_includes error.message, "99.0.0"
    assert_includes error.message, Kit::VERSION
    assert_includes error.message, "--force"
    assert_equal "tailored", read(".claude/agents/builder.md")
    assert_equal "99.0.0", JSON.parse(read("garage/.kit-version"))["version"]
  end

  def test_update_refuses_an_unparsable_recorded_version
    installer.install
    set_recorded(version: "not a version")
    assert_raises(Garage::Refused) { installer.update }
  end

  def test_update_with_force_downgrades
    installer.install
    set_recorded(version: "99.0.0")
    File.write(File.join(@project, ".claude/agents/builder.md"), "tailored")
    installer.update(force: true)
    refute_equal "tailored", read(".claude/agents/builder.md")
    assert_equal Kit::VERSION, JSON.parse(read("garage/.kit-version"))["version"]
  end

  def test_update_without_a_recorded_version_updates_normally
    installer.install
    set_recorded(drop: true)
    File.write(File.join(@project, ".claude/agents/builder.md"), "tailored")
    installer.update
    refute_equal "tailored", read(".claude/agents/builder.md")
    assert_equal Kit::VERSION, JSON.parse(read("garage/.kit-version"))["version"]
  end

  def test_update_needs_an_install
    assert_raises(Garage::Refused) { installer.update }
  end
end

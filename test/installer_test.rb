require_relative "test_helper"
require_relative "../lib/installer"

class InstallerTest < Minitest::Test
  KIT = File.expand_path("..", __dir__)

  def setup
    @tmp = Dir.mktmpdir("factory-install")
    @project = File.join(@tmp, "app")
    Dir.mkdir(@project)
    Factory::Shell.run("git", "init", "-q", "-b", "trunk", cwd: @project)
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
    assert exist?(".claude/skills/factory/SKILL.md")
    assert exist?(".claude/skills/idea/SKILL.md")
    assert exist?(".claude/agents/builder.md")
    assert File.executable?(File.join(@project, "factory/bin/job"))
    assert File.executable?(File.join(@project, "factory/checks.sh"))
    assert exist?("factory/project.md")
    assert_equal "trunk", JSON.parse(read("factory/config.json"))["base_branch"]
    assert_equal "/node_modules/\n/factory/jobs/\n/.worktrees/\n", read(".gitignore")
    assert_includes JSON.parse(read("factory/.kit-version"))["files"], "factory/bin/job"
    labels = @gh_calls.select { |a| a[0] == "label" }.map { |a| a[2] }
    assert_equal %w[factory idea factory:needs-info factory:needs-human factory:review-me], labels
  end

  def test_install_refuses_to_overwrite
    FileUtils.mkdir_p(File.join(@project, "factory"))
    File.write(File.join(@project, "factory/checks.sh"), "mine")
    error = assert_raises(Factory::Refused) { installer.install }
    assert_match %r{already exist.*factory/checks\.sh}m, error.message
    assert_equal "mine", read("factory/checks.sh")
  end

  def test_install_needs_write_access
    @permission = "READ"
    assert_raises(Factory::Refused) { installer.install }
  end

  def test_update_overwrites_kit_files_and_keeps_project_files
    installer.install
    File.write(File.join(@project, ".claude/agents/builder.md"), "tailored")
    File.write(File.join(@project, "factory/checks.sh"), "my checks")
    File.write(File.join(@project, "factory/project.md"), "my notes")
    File.write(File.join(@project, "factory/config.json"), JSON.generate("base_branch" => "trunk", "max_rounds" => 5))
    File.write(File.join(@project, "factory/bin/retired"), "old")
    version = JSON.parse(read("factory/.kit-version"))
    version["files"] << "factory/bin/retired"
    File.write(File.join(@project, "factory/.kit-version"), JSON.generate(version))

    u = installer
    u.update
    refute_equal "tailored", read(".claude/agents/builder.md")
    assert_equal "my checks", read("factory/checks.sh")
    assert_equal "my notes", read("factory/project.md")
    config = JSON.parse(read("factory/config.json"))
    assert_equal [5, "trunk", "sonnet"], [config["max_rounds"], config["base_branch"], config["models"]["intake"]]
    refute exist?("factory/bin/retired")
    assert(u.log.any? { |l| l.include?("factory/config.json: labels") })
  end

  def test_update_needs_an_install
    assert_raises(Factory::Refused) { installer.update }
  end
end

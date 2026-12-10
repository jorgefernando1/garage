require_relative "test_helper"
require_relative "../lib/kit/cli"
require "open3"

# The garage-kit command: the executable as a subprocess, with a stub `gh` on PATH.
class CLITest < Minitest::Test
  EXE = File.expand_path("../exe/garage-kit", __dir__)

  def setup
    @tmp = Dir.mktmpdir("garage-cli")
    @project = File.join(@tmp, "app")
    FileUtils.mkdir_p(@project)
    Garage::Shell.run("git", "init", "-q", "-b", "main", cwd: @project)
    File.write(File.join(@project, ".gitignore"), "/node_modules/\n")
    @bin = File.join(@tmp, "stub-bin")
    FileUtils.mkdir_p(@bin)
    File.write(File.join(@bin, "gh"), <<~SH)
      #!/usr/bin/env bash
      if [ "$1 $2" = "repo view" ]; then
        echo '{"nameWithOwner":"me/app","defaultBranchRef":{"name":"main"},"viewerPermission":"ADMIN"}'
      fi
    SH
    FileUtils.chmod(0o755, File.join(@bin, "gh"))
  end

  def teardown
    FileUtils.rm_rf(@tmp)
  end

  def kit(*args, cwd: @tmp)
    out, err, status = Open3.capture3({ "PATH" => "#{@bin}:#{ENV['PATH']}" }, EXE, *args, chdir: cwd)
    [out, err, status]
  end

  def version_file(dir) = JSON.parse(File.read(File.join(dir, "garage/.kit-version")))

  def test_version
    out, _, status = kit("version")
    assert status.success?
    assert_equal "#{Kit::VERSION}\n", out
    assert_equal "0.1.0", Kit::VERSION
  end

  def test_help_exits_zero_with_usage
    %w[help -h --help].each do |arg|
      out, _, status = kit(arg)
      assert status.success?, arg
      assert_match(/Usage/, out)
    end
  end

  def test_usage_errors_exit_nonzero_with_usage
    [[], ["bogus"], ["install", "a", "b"], ["install", "--bogus"], ["install", "--force"],
     ["update", "a", "b"], ["version", "x"], ["help", "x"]].each do |args|
      _, err, status = kit(*args)
      assert_equal 2, status.exitstatus, args.inspect
      assert_match(/Usage/, err, args.inspect)
    end
  end

  def test_install_in_project_with_a_dir
    out, err, status = kit("install", @project)
    assert status.success?, out + err
    assert File.exist?(File.join(@project, ".claude/skills/garage/SKILL.md"))
    assert File.executable?(File.join(@project, "garage/bin/job"))
    assert_equal "/node_modules/\n/garage/jobs/\n/.worktrees/\n", File.read(File.join(@project, ".gitignore"))
    assert_equal %w[files version], version_file(@project).keys.sort
    assert_equal Kit::VERSION, version_file(@project)["version"]
    assert_match(/Labels:/, out)
  end

  def test_install_in_project_from_the_current_folder
    out, err, status = kit("install", cwd: @project)
    assert status.success?, out + err
    assert File.exist?(File.join(@project, "garage/config.json"))
  end

  def test_install_alongside_with_project
    inst = File.join(@tmp, "app-garage")
    out, err, status = kit("install", "--project", @project, inst)
    assert status.success?, out + err
    assert_equal "../../app", JSON.parse(File.read(File.join(inst, "garage/config.json")))["project"]
    refute File.exist?(File.join(@project, "garage"))
    assert_equal "/node_modules/\n/.worktrees/\n", File.read(File.join(@project, ".gitignore"))
    assert_equal "Install the garage Kit\n", Garage::Shell.run("git", "log", "--format=%s", cwd: inst).out
  end

  def test_a_refusal_prints_the_log_then_the_message_and_exits_one
    kit("install", @project)
    out, err, status = kit("install", @project)
    assert_equal 1, status.exitstatus
    assert_match(/\AProject me\/app/, out)
    assert_match(/\Agarage-kit: these files already exist/, err)
  end

  def test_update_and_force
    kit("install", @project)
    path = File.join(@project, "garage/.kit-version")
    File.write(path, JSON.generate(version_file(@project).merge("version" => "99.0.0")))
    File.write(File.join(@project, ".claude/agents/builder.md"), "tailored")

    _, err, status = kit("update", @project)
    assert_equal 1, status.exitstatus
    assert_match(/99\.0\.0.*#{Regexp.escape(Kit::VERSION)}.*--force/m, err)
    assert_equal "tailored", File.read(File.join(@project, ".claude/agents/builder.md"))

    out, err, status = kit("update", "--force", @project)
    assert status.success?, out + err
    refute_equal "tailored", File.read(File.join(@project, ".claude/agents/builder.md"))
    assert_equal Kit::VERSION, version_file(@project)["version"]
    assert_equal %w[files version], version_file(@project).keys.sort
  end

  def test_update_from_the_current_folder
    kit("install", @project)
    out, err, status = kit("update", cwd: @project)
    assert status.success?, out + err
  end
end

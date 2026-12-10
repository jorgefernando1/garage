require_relative "test_helper"
require "open3"

# bin/release as a subprocess, in a copy of the Kit's release files in a temp git repo.
class ReleaseTest < Minitest::Test
  REPO = File.expand_path("..", __dir__)

  def setup
    @tmp = Dir.mktmpdir("garage-release")
    FileUtils.mkdir_p(File.join(@tmp, "bin"))
    FileUtils.mkdir_p(File.join(@tmp, "lib/kit"))
    FileUtils.mkdir_p(File.join(@tmp, "kit/garage/lib/garage"))
    FileUtils.cp(File.join(REPO, "bin/release"), File.join(@tmp, "bin/release"))
    FileUtils.cp(File.join(REPO, "lib/release.rb"), File.join(@tmp, "lib/release.rb"))
    FileUtils.cp(File.join(REPO, "kit/garage/lib/garage/shell.rb"), File.join(@tmp, "kit/garage/lib/garage/shell.rb"))
    FileUtils.cp(File.join(REPO, "lib/kit/version.rb"), File.join(@tmp, "lib/kit/version.rb"))
    File.write(File.join(@tmp, "notes.txt"), "notes\n")
    git("init", "-q", "-b", "main")
    git("add", ".")
    git("commit", "-qm", "init")
  end

  def teardown
    FileUtils.rm_rf(@tmp)
  end

  def write_version(v) = File.write(File.join(@tmp, "lib/kit/version.rb"), "module Kit\n  VERSION = \"#{v}\".freeze\nend\n")
  def version = File.read(File.join(@tmp, "lib/kit/version.rb"))[/VERSION = "([^"]+)"/, 1]
  def git(*args) = Garage::Shell.run("git", *args, cwd: @tmp).out
  def release(*args) = Open3.capture3(RbConfig.ruby, File.join(@tmp, "bin/release"), *args, chdir: @tmp)
  def state = [git("rev-parse", "HEAD"), git("tag", "--list"), git("status", "--porcelain")]

  def assert_bumped(kind, from, to)
    write_version(from)
    git("commit", "-qam", "Set #{from}", "--allow-empty")
    _, err, status = release("bump", kind)
    assert status.success?, err
    assert_equal to, version
    assert_equal "Bump version to #{to}\n", git("log", "-1", "--format=%s")
    assert_equal "tag\n", git("cat-file", "-t", "v#{to}")
    assert_equal git("rev-parse", "HEAD"), git("rev-parse", "v#{to}^{commit}")
    assert_equal "lib/kit/version.rb\n", git("show", "--name-only", "--format=", "HEAD")
    assert_equal "", git("status", "--porcelain")
  end

  def test_bumps
    assert_bumped("patch", "0.1.0", "0.1.1")
    assert_bumped("minor", "0.1.0", "0.2.0")
    assert_bumped("major", "0.1.0", "1.0.0")
    assert_bumped("minor", "1.2.3", "1.3.0")
    assert_bumped("major", "1.2.3", "2.0.0")
  end

  def refused(*args)
    before = state
    out, err, status = release(*args)
    refute status.success?
    assert_equal "", out
    assert_equal 1, err.lines.size, err
    assert_equal before, state
  end

  def test_refuses_a_modified_file
    File.write(File.join(@tmp, "notes.txt"), "changed\n")
    refused("bump", "patch")
  end

  def test_refuses_an_untracked_file
    File.write(File.join(@tmp, "stray"), "x\n")
    refused("bump", "patch")
  end

  def test_refuses_off_main
    git("checkout", "-q", "-b", "develop")
    refused("bump", "patch")
  end

  def test_refuses_a_bad_or_missing_kind
    refused("bump", "huge")
    refused("bump")
  end

  def test_refuses_an_existing_tag
    git("tag", "v0.1.1")
    refused("bump", "patch")
  end

  def test_refuses_a_malformed_version
    File.write(File.join(@tmp, "lib/kit/version.rb"), "module Kit\n  VERSION = \"x\"\nend\n")
    git("commit", "-qam", "break")
    refused("bump", "patch")
  end

  def test_a_failed_commit_leaves_nothing_behind
    hook = File.join(@tmp, ".git/hooks/pre-commit")
    File.write(hook, "#!/bin/sh\nexit 1\n")
    File.chmod(0o755, hook)
    before = state
    _, err, status = release("bump", "patch")
    refute status.success?
    refute_empty err
    assert_equal before, state
    assert_equal "0.1.0", version
  end

  def test_unknown_verb_fails_with_usage
    _, err, status = release("publish")
    refute status.success?
    assert_includes err, "Usage"
  end
end

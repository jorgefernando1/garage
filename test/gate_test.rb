require_relative "test_helper"

class GateTest < Minitest::Test
  include ProjectSandbox

  def test_passing_checks_pass_and_write_checks_md
    id = job_at("gate")
    r = gate(id)
    assert r.pass?
    checks = File.read(File.join(@pipeline.job_dir(id), "round-1", "checks.md"))
    assert_match(/\AGATE: PASS\nCOMMIT: \h{40}\n\n## Summary\n/, checks)
    assert_includes File.read(File.join(@pipeline.job_dir(id), "round-1", "checks.log")), "checks ok"
  end

  def test_failing_checks_fail
    id = job_at("gate")
    build(id, file: "FAIL", content: "")
    r = gate(id)
    refute r.pass?
    assert_equal 1, r.exit_code
  end

  def test_it_runs_the_main_checkouts_checks_not_the_branchs
    id = job_at("gate")
    build(id, file: "factory/checks.sh", content: "exit 0\n")
    build(id, file: "FAIL", content: "")
    r = gate(id)
    refute r.pass?
    assert_equal ["M factory/checks.sh"], r.protected
  end

  def test_adding_a_file_under_a_protected_pattern_is_allowed
    File.write(File.join(@root, "factory", "config.json"), JSON.generate("protected_paths" => ["db/*"]))
    sh("git", "commit", "-qam", "protect db", cwd: @root)
    sh("git", "push", "-q", "origin", "main", cwd: @root)
    id = job_at("gate")
    FileUtils.mkdir_p(File.join(@pipeline.load(id)["worktree"], "db"))
    build(id, file: "db/new.sql", content: "select 1;\n")
    assert gate(id).pass?
  end
end

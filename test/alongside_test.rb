require_relative "test_helper"
require_relative "../lib/installer"
require "open3"

# An alongside Installation: the real exe/garage-kit and scripts against temp git
# repos, with a stub `gh` on PATH that records the directory it was run in.
class AlongsideTest < Minitest::Test
  KIT = File.expand_path("..", __dir__)
  INSTALL = File.join(KIT, "exe", "garage-kit")

  def setup
    @tmp = Dir.mktmpdir("garage-alongside")
    @origin = File.join(@tmp, "origin.git")
    @project = File.join(@tmp, "app")
    @inst = File.join(@tmp, "app-garage")
    sh("git", "init", "--bare", "-q", "-b", "main", @origin, cwd: @tmp)
    sh("git", "clone", "-q", @origin, @project, cwd: @tmp)
    File.write(File.join(@project, "README.md"), "app\n")
    File.write(File.join(@project, ".gitignore"), "/node_modules/\n")
    sh("git", "add", ".", cwd: @project)
    sh("git", "commit", "-qm", "init", cwd: @project)
    sh("git", "push", "-q", "origin", "main", cwd: @project)
    FileUtils.mkdir_p(@inst)
    @bin = File.join(@tmp, "stub-bin")
    @gh_log = File.join(@tmp, "gh.log")
    FileUtils.mkdir_p(@bin)
    File.write(File.join(@bin, "gh"), <<~SH)
      #!/usr/bin/env bash
      echo "$PWD|$*" >> "#{@gh_log}"
      if [ "$1 $2" = "repo view" ]; then
        echo '{"nameWithOwner":"me/app","defaultBranchRef":{"name":"main"},"viewerPermission":"ADMIN"}'
      fi
    SH
    FileUtils.chmod(0o755, File.join(@bin, "gh"))
  end

  def teardown
    FileUtils.rm_rf(@tmp)
  end

  def sh(*cmd, cwd:) = Garage::Shell.run(*cmd, cwd: cwd).out

  def kit(*args, cwd: @inst)
    out, err, status = Open3.capture3({ "PATH" => "#{@bin}:#{ENV['PATH']}" }, INSTALL, *args, chdir: cwd)
    [out + err, status]
  end

  def install(*args, cwd: @inst) = kit("install", *args, cwd: cwd)

  def gh_calls = File.exist?(@gh_log) ? File.readlines(@gh_log, chomp: true).map { |l| l.split("|", 2) } : []
  def config(dir = @inst) = JSON.parse(File.read(File.join(dir, "garage/config.json")))
  def real(path) = File.realpath(path)

  def test_installs_into_the_current_directory_for_a_sibling_project
    out, status = install("--project", @project)
    assert status.success?, out
    assert File.exist?(File.join(@inst, ".claude/skills/garage/SKILL.md"))
    assert File.executable?(File.join(@inst, "garage/bin/job"))
    assert File.exist?(File.join(@inst, "garage/project.md"))
    refute File.exist?(File.join(@project, "garage"))
    refute File.exist?(File.join(@project, ".claude"))
    assert_equal "../../app", config["project"]
    assert_equal "main", config["base_branch"]
    assert_equal "/garage/jobs/\n", File.read(File.join(@inst, ".gitignore"))
  end

  def test_an_unrelated_project_path_is_written_absolute
    other = Dir.mktmpdir("garage-elsewhere")
    inst = File.join(other, "deep", "garage")
    FileUtils.mkdir_p(inst)
    out, status = install("--project", @project, cwd: inst)
    assert status.success?, out
    assert_equal @project, config(inst)["project"]
  ensure
    FileUtils.rm_rf(other)
  end

  def test_labels_are_created_with_gh_run_in_the_project
    install("--project", @project)
    labels = gh_calls.select { |_, a| a.start_with?("label create") }
    assert_equal 6, labels.size
    assert(labels.all? { |dir, _| real(dir) == real(@project) })
    assert(gh_calls.select { |_, a| a.start_with?("repo view") }.all? { |dir, _| real(dir) == real(@project) })
  end

  def test_the_project_gitignore_line_is_appended_uncommitted_and_not_duplicated
    head = sh("git", "rev-parse", "HEAD", cwd: @project)
    out, = install("--project", @project)
    assert_equal "/node_modules/\n/.worktrees/\n", File.read(File.join(@project, ".gitignore"))
    assert_equal " M .gitignore\n", sh("git", "status", "--short", cwd: @project)
    assert_equal head, sh("git", "rev-parse", "HEAD", cwd: @project)
    assert_match(/Commit the new \/\.worktrees\/ line/, out)

    kit("update")
    assert_equal "/node_modules/\n/.worktrees/\n", File.read(File.join(@project, ".gitignore"))
    assert_equal head, sh("git", "rev-parse", "HEAD", cwd: @project)
  end

  def test_an_existing_worktrees_line_leaves_the_project_untouched
    File.write(File.join(@project, ".gitignore"), "/.worktrees/\n")
    sh("git", "commit", "-qam", "ignore", cwd: @project)
    out, = install("--project", @project)
    assert_equal "", sh("git", "status", "--short", cwd: @project)
    refute_match(/Commit the new/, out)
  end

  def test_a_new_folder_is_git_inited_with_a_first_commit_that_ignores_jobs
    install("--project", @project)
    assert_equal "Install the garage Kit\n", sh("git", "log", "--format=%s", cwd: @inst)
    assert_equal "", sh("git", "status", "--short", cwd: @inst)
    assert_includes sh("git", "ls-files", cwd: @inst), "garage/config.json"
    FileUtils.mkdir_p(File.join(@inst, "garage/jobs/001-x"))
    File.write(File.join(@inst, "garage/jobs/001-x/job.json"), "{}")
    assert_equal "", sh("git", "status", "--short", cwd: @inst)
  end

  def test_an_existing_repo_is_not_reinited_or_committed_to
    sh("git", "init", "-q", cwd: @inst)
    File.write(File.join(@inst, "NOTES.md"), "mine\n")
    sh("git", "add", ".", cwd: @inst)
    sh("git", "commit", "-qm", "mine", cwd: @inst)
    out, status = install("--project", @project)
    assert status.success?, out
    assert_equal "mine\n", sh("git", "log", "--format=%s", cwd: @inst)
    assert_includes sh("git", "status", "--short", cwd: @inst), "garage/"
  end

  def test_refuses_when_the_folder_already_has_a_garage
    FileUtils.mkdir_p(File.join(@inst, "garage"))
    out, status = install("--project", @project)
    refute status.success?
    assert_match(/already exist/, out)
    assert_equal "/node_modules/\n", File.read(File.join(@project, ".gitignore"))
    assert_empty gh_calls.select { |_, a| a.start_with?("label") }
  end

  def test_refuses_to_install_into_the_kit_repo
    out, status = install("--project", @project, cwd: KIT)
    refute status.success?
    assert_match(/Kit repo itself/, out)
    refute File.exist?(File.join(KIT, "garage"))
  end

  def test_refuses_a_project_that_is_not_a_git_root
    plain = File.join(@tmp, "plain")
    FileUtils.mkdir_p(plain)
    out, status = install("--project", plain)
    refute status.success?
    assert_match(/isn't the root of a git repository/, out)
  end

  def test_update_with_no_path_updates_the_current_directory
    install("--project", @project)
    File.write(File.join(@inst, ".claude/agents/builder.md"), "tailored")
    File.write(File.join(@inst, "garage/project.md"), "my notes")
    cfg = config.tap { |c| c.delete("max_rounds") }
    File.write(File.join(@inst, "garage/config.json"), JSON.generate(cfg))
    File.delete(@gh_log)
    out, status = kit("update")
    assert status.success?, out
    refute_equal "tailored", File.read(File.join(@inst, ".claude/agents/builder.md"))
    assert_equal "my notes", File.read(File.join(@inst, "garage/project.md"))
    assert_equal 3, config["max_rounds"]
    assert_equal "../../app", config["project"]
    assert_match(/ M garage\/config\.json/, out)
    refute_match(/\.worktrees/, File.read(File.join(@inst, ".gitignore")))
    labels = gh_calls.select { |_, a| a.start_with?("label create") }
    assert_equal 6, labels.size
    assert(labels.all? { |dir, _| real(dir) == real(@project) })
  end

  def test_update_with_an_explicit_path_still_works
    install("--project", @project)
    out, status = kit("update", @inst, cwd: @tmp)
    assert status.success?, out
  end

  def test_update_adds_project_to_an_older_config
    install("--project", @project)
    in_project = File.join(@tmp, "plain-app")
    FileUtils.mkdir_p(in_project)
    sh("git", "init", "-q", cwd: in_project)
    out, status = kit("install", in_project, cwd: @tmp)
    assert status.success?, out
    assert_equal "..", config(in_project)["project"]
    old = config(in_project).tap { |c| c.delete("project") }
    File.write(File.join(in_project, "garage/config.json"), JSON.generate(old))
    out, status = kit("update", cwd: in_project)
    assert status.success?, out
    assert_equal "..", config(in_project)["project"]
    assert_equal "/garage/jobs/\n/.worktrees/\n", File.read(File.join(in_project, ".gitignore"))
  end

  # ---- a Job in an alongside Installation ---------------------------------

  def test_dir_picks_where_the_garage_is_installed
    target = File.join(@tmp, "elsewhere", "garage-folder")
    out, status = install("--project", @project, target, cwd: @tmp)
    assert status.success?, out
    assert File.exist?(File.join(target, "garage/config.json"))
    refute File.exist?(File.join(@inst, "garage"))
  end

  def test_extra_arguments_are_a_usage_error
    out, status = install("--project", @project, @inst, @tmp, cwd: @tmp)
    refute status.success?
    assert_match(/Usage/i, out)
  end

  def test_a_job_keeps_files_in_the_installation_and_the_worktree_in_the_project
    out, status = install("--project", @project)
    assert status.success?, out
    File.write(File.join(@inst, "garage/checks.sh"), "#!/usr/bin/env bash\ntest -f README.md && echo checks ok\n")
    gh = FakeGitHub.new
    gh.add_issue(1)
    pipeline = Garage::Pipeline.new(root: @inst, github: gh)
    assert_equal real(@project), real(pipeline.project_root)

    job = pipeline.create(1)
    assert_equal File.join(@project, ".worktrees", job["id"]), job["worktree"]
    assert File.exist?(File.join(@inst, "garage/jobs", job["id"], "job.json"))
    refute File.exist?(File.join(@project, "garage"))
    header = pipeline.prompt_header(job)
    assert_includes header, "Installation: #{@inst}. Project: #{@project}."
    assert_includes header, "Worktree: #{@project}/.worktrees/#{job['id']}."

    File.write(File.join(pipeline.job_dir(job["id"]), "intake.md"),
               "DECISION: ACCEPT\nRISK: low\nSURFACES: none\nRESCOPED: no\n\n## Summary\n- ok\n")
    job = pipeline.save(pipeline.sync(pipeline.advance(pipeline.sync(job), "spec")))
    assert File.directory?(File.join(@project, ".worktrees", job["id"]))
    assert_equal "garage/#{job['id']}", sh("git", "branch", "--show-current", cwd: job["worktree"]).strip
    assert_includes sh("git", "worktree", "list", cwd: @project), ".worktrees/#{job['id']}"

    File.write(File.join(pipeline.job_dir(job["id"]), "spec.md"), "# Spec\n")
    job = pipeline.save(pipeline.advance(job, "build"))
    File.write(File.join(job["worktree"], "feature.rb"), "puts 1\n")
    sh("git", "add", "feature.rb", cwd: job["worktree"])
    sh("git", "commit", "-qm", "Build", cwd: job["worktree"])
    result = Garage::Gate.new(root: @inst).run(job["id"])
    assert result.pass?
    assert File.exist?(File.join(@inst, "garage/jobs", job["id"], "round-1/checks.md"))
    refute File.exist?(File.join(@project, "garage"))
  end
end

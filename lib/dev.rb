require "fileutils"
require "json"
require "open3"
require "timeout"
require_relative "installer"
require_relative "dev_config"

module Kit
  # Develops the Kit against a dummy Project. One shared dummy repo holds an
  # installation per garage branch: an orphan branch of its own, checked out as
  # a worktree under <dummy>/installations/<name>, with its own labels and its
  # own base branch. The installation is a build output of this repo: edits
  # happen here, `refresh` carries them over.
  class Dev
    IDENTITY = { "user.name" => "Garage Dummy", "user.email" => "garage-dummy@example.invalid" }.freeze
    FIXTURE = "dummy".freeze

    Result = Struct.new(:scenario, :issue, :expect, :stage, :job, :issue_url, :pr_url, :notes, :transcript) do
      def ok? = stage == expect
    end

    attr_reader :log, :path, :name

    def self.slug(text) = text.to_s.strip.gsub(/[^A-Za-z0-9._-]+/, "-").gsub(/\A[-.]+|-+\z/, "")

    # Creates the dummy repo. With a remote it clones it; without one it makes
    # a local bare repo next to it to stand in for GitHub.
    def self.init(kit_root:, dummy:, remote: nil)
      dummy = File.expand_path(dummy)
      raise Garage::Refused, "#{dummy} already exists" if File.exist?(dummy)
      if remote
        Garage::Shell.run("git", "clone", remote, dummy)
      else
        bare = "#{dummy}-origin.git"
        raise Garage::Refused, "#{bare} already exists" if File.exist?(bare)
        Garage::Shell.run("git", "init", "--bare", "-q", "-b", "main", bare)
        Garage::Shell.run("git", "clone", "-q", bare, dummy)
        configure(dummy)
        File.write(File.join(dummy, "README.md"), "# garage-dummy\n\nInstallations of the garage, one branch each. Made by `bin/dev`.\n")
        Garage::Shell.run("git", "add", ".", cwd: dummy)
        Garage::Shell.run("git", "commit", "-qm", "Start the dummy repo", cwd: dummy)
        Garage::Shell.run("git", "push", "-q", "origin", "main", cwd: dummy)
      end
      configure(dummy)
      dummy
    end

    def self.configure(dummy)
      IDENTITY.each { |k, v| Garage::Shell.run("git", "config", k, v, cwd: dummy) }
      exclude = File.join(dummy, ".git", "info", "exclude")
      FileUtils.mkdir_p(File.dirname(exclude))
      existing = File.exist?(exclude) ? File.read(exclude) : ""
      File.write(exclude, existing + "/installations/\n") unless existing.lines.map(&:strip).include?("/installations/")
    end

    # `gh` is a callable taking gh arguments and returning stdout, `runner` one
    # taking (directory, prompt) and returning [output, ok]; tests fake both.
    def initialize(kit_root:, dummy:, name:, gh: nil, runner: nil, config: DevConfig::DEFAULTS)
      @kit = File.expand_path(kit_root)
      @dummy = File.expand_path(dummy)
      @config = config
      @runner = runner
      @name = self.class.slug(name)
      raise Garage::Refused, "no usable installation name from #{name.inspect}" if @name.empty? || @name == "main"
      @path = File.join(@dummy, "installations", @name)
      @gh = gh
      @log = []
    end

    # Creates the installation, or refreshes it from the Kit as it is now.
    def refresh
      ensure_dummy
      git(@dummy, "fetch", "-q", "origin", check: false)
      fresh = add_worktree
      if fresh
        FileUtils.cp_r(File.join(@kit, FIXTURE, "app", "."), @path)
        installer.install
        overlay
      else
        refuse_drift
        git(@path, "merge", "-q", "--ff-only", "origin/#{@name}") if remote_branch?
        installer.update
      end
      @log.concat(installer.log.reject { |l| l.start_with?("Done. In Claude Code") })
      commit(fresh)
      git(@path, "push", "-q", "-u", "origin", @name)
      say "Installation #{@name} is at #{@path} (#{offline? ? 'local origin, no GitHub' : 'pushed'})"
      say "Next: cd #{@path} && claude"
    end

    # Files the scenario's issue under the installation's queue label.
    # Returns the issue number, or nil offline.
    def scenario(scenario)
      spec = scenario_spec(scenario)
      require_installed
      if offline?
        say "Offline: would file \"#{spec[:title]}\" with label #{queue_label}"
        return nil
      end
      url = gh("issue", "create", "--title", spec[:title], "--body", spec[:body], "--label", queue_label).strip
      say "Filed #{url}"
      url[/\d+\z/].to_i
    end

    # Refreshes the installation, runs each scenario's Job with a headless
    # Claude session, and checks where the Job ended against the scenario's
    # `expect`. Writes an evidence report; cleans up when everything matched.
    def verify(names = nil, keep: false)
      names = Array(names).empty? ? Array(@config.dig("verify", "scenarios")) : Array(names)
      raise Garage::Refused, "no scenarios to verify; name some or set verify.scenarios in dev.json" if names.empty?
      specs = names.to_h { |n| [n, scenario_spec(n)] }
      specs.each { |n, spec| raise Garage::Refused, "scenario #{n} has no `expect:` line, so it can't be verified automatically; run it by hand" unless spec[:expect] }
      ensure_dummy
      raise Garage::Refused, "verify needs the dummy repo on GitHub: set dummy_remote in dev.local.json" if offline?
      refresh
      results = names.map { |n| run_scenario(n, specs[n]) }
      report = write_evidence(results)
      results.each { |r| say "#{r.ok? ? 'PASS' : 'FAIL'} #{r.scenario}: expected #{r.expect}, ended #{r.stage || 'with no Job'}#{r.pr_url ? " (#{r.pr_url})" : ''}" }
      say "Evidence: #{report}"
      clean if results.all?(&:ok?) && !keep
      results
    end

    # Removes the installation: its issues and PRs, branches and worktree.
    def clean
      ensure_dummy
      require_installed
      config = Garage::Config.load(File.join(@path, "garage", "config.json"))
      branches = job_branches
      job_issues = jobs.map { |j| j["issue"] }
      unless offline?
        gh_list("pr", "list", "--base", @name, "--state", "open").each { |n| gh("pr", "close", n.to_s); say "  closed PR ##{n}" }
        # A rejected Job drops the queue label, so the Jobs' own issues count too.
        labelled = config["labels"].each_value.flat_map { |label| gh_list("issue", "list", "--label", label, "--state", "open") }
        (labelled + job_issues).uniq.each { |n| (gh("issue", "close", n.to_s); say "  closed issue ##{n}") rescue nil }
        config["labels"].each_value { |label| (gh("label", "delete", label, "--yes") rescue nil) }
        say "  deleted its labels"
      end
      git(@dummy, "worktree", "remove", "--force", @path)
      git(@dummy, "worktree", "prune")
      (branches + [@name]).each do |b|
        git(@dummy, "branch", "-D", b, check: false)
        git(@dummy, "push", "-q", "origin", "--delete", b, check: false)
        say "  - #{b}"
      end
      say "Removed #{@name}"
    end

    def self.installations(dummy)
      dir = File.join(File.expand_path(dummy), "installations")
      Dir.exist?(dir) ? Dir.children(dir).sort : []
    end

    private

    def say(line) = @log << line
    def git(cwd, *args, check: true) = Garage::Shell.run("git", *args, cwd: cwd, check: check)
    def gh(*args) = @gh ? @gh.call(*args) : Garage::Shell.run("gh", *args, cwd: @path).out

    def gh_list(*args) = JSON.parse(gh(*args, "--json", "number")).map { |r| r["number"] }

    def queue_label = Garage::Config.load(File.join(@path, "garage", "config.json")).dig("labels", "queue")

    # A scenario file: optional `expect: <stage>` front matter, then `# title`, then the body.
    def scenario_spec(scenario)
      file = File.join(@kit, FIXTURE, "scenarios", "#{scenario}.md")
      raise Garage::Refused, "no scenario #{scenario}; have: #{scenarios.join(', ')}" unless File.exist?(file)
      text = File.read(file)
      expect = nil
      if (m = text.match(/\A---\n(.*?)\n---\n/m))
        expect = m[1][/^expect:\s*(\S+)/, 1]
        text = m.post_match
      end
      title, body = text.split("\n", 2)
      { title: title.sub(/\A#\s*/, "").strip, body: body.to_s.strip, expect: expect }
    end

    def run_scenario(name, spec)
      say "Scenario #{name}"
      number = scenario(name)
      output, ok = runner.call(@path, "/garage run #{number}")
      job = jobs.find { |j| j["issue"] == number }
      notes = ok ? [] : ["the Claude session did not finish cleanly"]
      notes << "no Job was created for issue ##{number}" unless job
      Result.new(name, number, spec[:expect], job&.fetch("stage"), job&.fetch("id"), job&.fetch("issue_url", nil),
                 job&.fetch("pr_url", nil), notes + job_notes(job), output.to_s)
    end

    def jobs = Dir.glob(File.join(@path, "garage", "jobs", "*", "job.json")).map { |f| JSON.parse(File.read(f)) }

    # The first line of each file an agent left for the Job, as a summary.
    def job_notes(job)
      return [] unless job
      dir = File.join(@path, "garage", "jobs", job["id"])
      files = Dir.glob(File.join(dir, "**", "*.md")).sort.reject { |f| File.basename(f).start_with?("issue") }
      files.map { |f| "#{f.delete_prefix("#{dir}/")}: #{File.foreach(f).first.to_s.strip}" }
    end

    def runner = @runner || method(:run_claude)

    def run_claude(dir, prompt)
      args = ["claude", "-p", prompt, *Array(@config.dig("verify", "claude_args"))]
      limit = @config.dig("verify", "timeout_minutes").to_f * 60
      Open3.popen2e(*args, chdir: dir, pgroup: true) do |stdin, out, wait|
        stdin.close
        reader = Thread.new { out.read }
        begin
          Timeout.timeout(limit) { [reader.value, wait.value.success?] }
        rescue Timeout::Error
          Process.kill("TERM", -wait.pid) rescue nil
          ["#{reader.value}\n(stopped after #{@config.dig('verify', 'timeout_minutes')} minutes)", false]
        end
      end
    end

    def write_evidence(results)
      dir = File.join(@kit, "tmp", "verify")
      FileUtils.mkdir_p(dir)
      file = File.join(dir, "#{@name}.md")
      sha = JSON.parse(File.read(File.join(@path, "garage", ".kit-version")))["commit"].to_s[0, 7]
      lines = ["# Dummy verification: #{@name}", "", "Kit #{sha} against #{origin_url}", "",
               "| Scenario | Expected | Ended | Result | Issue | PR |", "|---|---|---|---|---|---|"]
      results.each do |r|
        lines << "| #{r.scenario} | #{r.expect} | #{r.stage || 'no Job'} | #{r.ok? ? 'pass' : 'FAIL'} | #{r.issue_url || "##{r.issue}"} | #{r.pr_url || '-'} |"
      end
      results.each do |r|
        lines.concat(["", "## #{r.scenario}", "", "Job `#{r.job || '-'}`", ""])
        lines.concat(r.notes.map { |n| "- #{n}" })
      end
      File.write(file, lines.join("\n") + "\n")
      file
    end

    def scenarios = Dir.children(File.join(@kit, FIXTURE, "scenarios")).grep(/\.md\z/).map { |f| f.sub(/\.md\z/, "") }.reject { |s| s == "README" }.sort

    # Clones the configured dummy repo the first time, so there is nothing to set up by hand.
    def ensure_dummy
      if !File.exist?(File.join(@dummy, ".git")) && @config["dummy_remote"]
        self.class.init(kit_root: @kit, dummy: @dummy, remote: @config["dummy_remote"])
        say "Cloned #{@config['dummy_remote']} into #{@dummy}"
      end
      raise Garage::Refused, "#{@dummy} isn't a git repo; run `bin/dev init` or set dummy_remote in dev.local.json" unless File.exist?(File.join(@dummy, ".git"))
      self.class.configure(@dummy)
    end

    def require_installed
      raise Garage::Refused, "no installation #{@name} at #{@path}; run `bin/dev #{@name}` first" unless File.exist?(File.join(@path, "garage", ".kit-version"))
    end

    # The branches the installation's Jobs made, from their job.json files.
    def job_branches
      Dir.glob(File.join(@path, "garage", "jobs", "*", "job.json")).filter_map do |f|
        JSON.parse(File.read(f))["branch"]
      end.uniq
    end

    def origin_url = git(@dummy, "remote", "get-url", "origin", check: false).out.strip
    def offline? = @gh.nil? && !origin_url.include?("github.com")
    def remote_branch? = git(@dummy, "rev-parse", "--verify", "-q", "origin/#{@name}", check: false).ok?
    def local_branch? = git(@dummy, "rev-parse", "--verify", "-q", "refs/heads/#{@name}", check: false).ok?

    # True when the installation starts empty (a new orphan branch).
    def add_worktree
      return !File.exist?(File.join(@path, "garage", ".kit-version")) if File.exist?(@path)
      FileUtils.mkdir_p(File.dirname(@path))
      if local_branch?
        git(@dummy, "worktree", "add", @path, @name)
      elsif remote_branch?
        git(@dummy, "worktree", "add", "--track", "-b", @name, @path, "origin/#{@name}")
      else
        git(@dummy, "worktree", "add", "--orphan", "-b", @name, @path)
        return true
      end
      !File.exist?(File.join(@path, "garage", ".kit-version"))
    end

    def installer
      @installer ||= Kit::Installer.new(kit_root: @kit, project: @path, gh: @gh || (offline? ? offline_gh : nil), overrides: overrides)
    end

    def overrides
      defaults = Garage::Config::DEFAULTS["labels"]
      own = { "base_branch" => @name, "labels" => defaults.transform_values { |v| "#{@name}:#{v}" } }
      Garage::Config.deep_merge(@config["installation_config"], own)
    end

    def offline_gh
      lambda do |*args|
        next "" unless args[0] == "repo"
        JSON.generate("nameWithOwner" => "local/garage-dummy", "defaultBranchRef" => { "name" => @name }, "viewerPermission" => "ADMIN")
      end
    end

    # The fixture's Project-owned files replace the installer's starter ones.
    def overlay
      FileUtils.cp_r(File.join(@kit, FIXTURE, "garage", "."), File.join(@path, "garage"))
      say "  ~ garage/checks.sh, garage/project.md (from #{FIXTURE}/garage)"
    end

    def refuse_drift
      files = JSON.parse(File.read(File.join(@path, "garage", ".kit-version")))["files"]
      drift = git(@path, "status", "--porcelain", "--", *files).out
      return if drift.strip.empty?
      raise Garage::Refused, "Kit-owned files were edited in the installation; make the change in the Kit and undo it there " \
                             "(git -C #{@path} checkout -- .):\n#{drift}"
    end

    def commit(fresh)
      git(@path, "add", "-A")
      return say("Nothing changed: the Kit is already installed as it is") if git(@path, "status", "--porcelain").out.strip.empty?
      info = JSON.parse(File.read(File.join(@path, "garage", ".kit-version")))
      sha = info["commit"].to_s[0, 7] + (info["dirty"] ? "+dirty" : "")
      git(@path, "commit", "-qm", fresh ? "Install the Kit (#{sha})" : "Update Kit to #{sha}")
    end
  end
end

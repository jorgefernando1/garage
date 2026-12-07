require "fileutils"
require "json"
require_relative "installer"

module Kit
  # Develops the Kit against a dummy Project. One shared dummy repo holds an
  # installation per garage branch: an orphan branch of its own, checked out as
  # a worktree under <dummy>/installations/<name>, with its own labels and its
  # own base branch. The installation is a build output of this repo: edits
  # happen here, `refresh` carries them over. See PROPOSAL-dev-dummy.md.
  class Dev
    IDENTITY = { "user.name" => "Garage Dummy", "user.email" => "garage-dummy@example.invalid" }.freeze
    FIXTURE = "dummy".freeze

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

    def initialize(kit_root:, dummy:, name:, gh: nil)
      @kit = File.expand_path(kit_root)
      @dummy = File.expand_path(dummy)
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
    def scenario(scenario)
      file = File.join(@kit, FIXTURE, "scenarios", "#{scenario}.md")
      raise Garage::Refused, "no scenario #{scenario}; have: #{scenarios.join(', ')}" unless File.exist?(file)
      require_installed
      title, body = File.read(file).split("\n", 2)
      title = title.sub(/\A#\s*/, "")
      label = Garage::Config.load(File.join(@path, "garage", "config.json")).dig("labels", "queue")
      if offline?
        say "Offline: would file \"#{title}\" with label #{label}"
      else
        url = Garage::Shell.run("gh", "issue", "create", "--title", title, "--body", body.to_s.strip, "--label", label, cwd: @path).out.strip
        say "Filed #{url}"
      end
    end

    # Removes the installation: its issues and PRs, branches and worktree.
    def clean
      ensure_dummy
      require_installed
      config = Garage::Config.load(File.join(@path, "garage", "config.json"))
      branches = job_branches
      unless offline?
        gh_list("pr", "list", "--base", @name, "--state", "open").each { |n| gh("pr", "close", n.to_s); say "  closed PR ##{n}" }
        config["labels"].each_value do |label|
          gh_list("issue", "list", "--label", label, "--state", "open").each { |n| gh("issue", "close", n.to_s); say "  closed issue ##{n}" }
        end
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
    def gh(*args) = Garage::Shell.run("gh", *args, cwd: @path).out

    def gh_list(*args) = JSON.parse(gh(*args, "--json", "number")).map { |r| r["number"] }

    def scenarios = Dir.children(File.join(@kit, FIXTURE, "scenarios")).grep(/\.md\z/).map { |f| f.sub(/\.md\z/, "") }.reject { |s| s == "README" }.sort

    def ensure_dummy
      raise Garage::Refused, "#{@dummy} isn't a git repo; run `bin/dev init` first" unless File.exist?(File.join(@dummy, ".git"))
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
    def offline? = !origin_url.include?("github.com")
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
      { "base_branch" => @name, "labels" => defaults.transform_values { |v| "#{@name}:#{v}" } }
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

require "fileutils"
require "json"
require_relative "../kit/garage/lib/garage/config"
require_relative "../kit/garage/lib/garage/shell"
require_relative "kit/version"

module Kit
  # Installs the Kit into an Installation, or updates one. An in-project
  # Installation is the Project's own root; an alongside one is a separate
  # folder that points at the Project with `project` in garage/config.json
  # (docs/adr/0003).
  # Kit-owned files (everything under kit/) are copied and overwritten on update.
  # Project-owned files (everything under project/, plus garage/config.json)
  # are written once at install and never overwritten. See docs/adr/0001.
  class Installer
    JOBS_IGNORE = "/garage/jobs/".freeze
    WORKTREES_IGNORE = "/.worktrees/".freeze
    VERSION_FILE = "garage/.kit-version".freeze
    EXECUTABLE = %r{\Agarage/bin/|\Agarage/checks\.sh\z}

    attr_reader :log

    # `gh` is a callable taking gh arguments and returning stdout; tests fake it.
    # `overrides` are config values written at install instead of the defaults.
    #
    # `project:` alone is an in-project Installation (the Project's root), or,
    # for `update`, the Installation's folder. With `installation:` too, it is
    # an alongside install of the Kit into that folder for the Project at `project:`.
    def initialize(kit_root:, project: nil, installation: nil, gh: nil, overrides: {})
      @kit = File.expand_path(kit_root)
      @root = File.expand_path(installation || project)
      @alongside_arg = installation ? File.expand_path(project) : nil
      @project_root = @alongside_arg || (installation ? nil : @root)
      @gh = gh || ->(*args) { Garage::Shell.run("gh", *args, cwd: project_root).out }
      @overrides = overrides
      @log = []
    end

    def install
      if @alongside_arg
        refuse_kit_repo
        FileUtils.mkdir_p(@root)
      end
      repo = check_project
      clashes = (kit_files + project_files + ["garage/config.json"]).select { |f| File.exist?(target(f)) }
      clashes.unshift("garage/") if @alongside_arg && File.exist?(target("garage")) && !clashes.any? { |f| f.start_with?("garage/") }
      raise Garage::Refused, "these files already exist in #{@root}:\n  #{clashes.join("\n  ")}" unless clashes.empty?

      say "Copying"
      kit_files.each { |f| copy(File.join(@kit, "kit", f), f) }
      project_files.each { |f| copy(File.join(@kit, "project", f), f) }
      config = JSON.parse(JSON.generate(Garage::Config::DEFAULTS))
      config["base_branch"] = repo.dig("defaultBranchRef", "name")
      config["project"] = relative_project if @alongside_arg
      config = Garage::Config.deep_merge(config, @overrides)
      write_config(config)
      say "  + garage/config.json (base_branch #{config['base_branch']})"
      gitignore
      labels(config)
      write_version
      project_gitignore if alongside?
      first_commit if @alongside_arg
      say "Done. In Claude Code, from #{@root}, run:\n\n  /garage setup"
    end

    def update(force: false)
      @project_root = nil # read from the Installation's config
      version_path = target(VERSION_FILE)
      raise Garage::Refused, "#{@root} has no #{VERSION_FILE}; install the Kit first" unless File.exist?(version_path)
      recorded = JSON.parse(File.read(version_path))
      old_files = recorded["files"]
      refuse_downgrade(recorded["version"]) if recorded.key?("version") && !force
      raise Garage::Refused, "`project` in #{target('garage/config.json')} points at #{project_root}, which isn't a folder" unless File.directory?(project_root)

      say "Updating Kit-owned files"
      kit_files.each { |f| copy(File.join(@kit, "kit", f), f, overwrite: true) }
      (old_files - kit_files).each do |f|
        next unless File.exist?(target(f))
        File.delete(target(f))
        say "  - #{f}"
      end
      config_path = target("garage/config.json")
      config, added = Garage::Config.add_missing(File.exist?(config_path) ? JSON.parse(File.read(config_path)) : {})
      unless added.empty?
        write_config(config)
        say "  + garage/config.json: #{added.join(', ')}"
      end
      gitignore
      labels(Garage::Config.load(config_path))
      write_version
      project_gitignore if alongside?
      say "Review and commit the changes:\n\n#{Garage::Shell.run('git', 'status', '--short', cwd: @root, check: false).out}"
    end

    private

    def say(line) = @log << line
    def target(f) = File.join(@root, f)

    # The Project checkout: from the Installation's config, unless the
    # installer was told (an alongside install, before any config exists).
    def project_root
      @project_root ||= Garage::Config.project_root(@root)
    end

    def alongside? = File.expand_path(project_root) != File.expand_path(@root)

    # Relative to garage/ (`../../name`) for a sibling Project, else the absolute path.
    def relative_project
      return File.join("..", "..", File.basename(@project_root)) if File.dirname(@project_root) == File.dirname(@root)
      @project_root
    end

    def refuse_downgrade(recorded)
      newer = begin
        Gem::Version.new(recorded.to_s) > Gem::Version.new(VERSION)
      rescue ArgumentError
        true
      end
      return unless newer
      raise Garage::Refused, "#{@root} has Kit #{recorded.inspect} but this is garage-kit #{VERSION}; " \
                             "updating would downgrade it. Use `garage-kit update --force` to do it anyway"
    end

    def refuse_kit_repo
      root = File.exist?(@root) ? File.realpath(@root) : @root
      kit = File.realpath(@kit)
      return unless root == kit || root.start_with?("#{kit}/")
      raise Garage::Refused, "#{@root} is the Kit repo itself; run `garage-kit install --project <project> <folder>` with a separate folder"
    end

    def files_under(dir)
      base = File.join(@kit, dir)
      Dir.glob("**/*", File::FNM_DOTMATCH, base: base)
         .select { |f| File.file?(File.join(base, f)) }
         .sort
    end

    def kit_files = @kit_files ||= files_under("kit")
    def project_files = @project_files ||= files_under("project")

    def check_project
      raise Garage::Refused, "#{@project_root} isn't a folder" unless File.directory?(@project_root)
      raise Garage::Refused, "#{@project_root} is the Installation's own folder; for an in-project install run `garage-kit install` from that folder (or `cd` to it first)" if @alongside_arg && File.realpath(@project_root) == File.realpath(@root)
      top = Garage::Shell.run("git", "rev-parse", "--show-toplevel", cwd: @project_root, check: false)
      raise Garage::Refused, "#{@project_root} isn't the root of a git repository" unless top.ok? && File.realpath(top.out.strip) == File.realpath(@project_root)
      repo = JSON.parse(@gh.call("repo", "view", "--json", "nameWithOwner,defaultBranchRef,viewerPermission"))
      unless %w[ADMIN MAINTAIN WRITE].include?(repo["viewerPermission"])
        raise Garage::Refused, "your gh user has #{repo['viewerPermission']} on #{repo['nameWithOwner']}; it needs write access"
      end
      say "Project #{repo['nameWithOwner']}, default branch #{repo.dig('defaultBranchRef', 'name')}"
      repo
    end

    def copy(src, f, overwrite: false)
      changed = !File.exist?(target(f)) || File.read(target(f)) != File.read(src)
      return unless changed || !overwrite
      FileUtils.mkdir_p(File.dirname(target(f)))
      FileUtils.cp(src, target(f))
      FileUtils.chmod(0o755, target(f)) if f.match?(EXECUTABLE)
      say "  #{overwrite ? '~' : '+'} #{f}"
    end

    def write_config(config)
      FileUtils.mkdir_p(File.dirname(target("garage/config.json")))
      File.write(target("garage/config.json"), JSON.pretty_generate(config) + "\n")
    end

    # The Installation's .gitignore. Worktrees live in the Project, so an
    # alongside Installation ignores only the Jobs.
    def gitignore
      append_ignores(@root, alongside? ? [JOBS_IGNORE] : [JOBS_IGNORE, WORKTREES_IGNORE])
    end

    # The Project's .gitignore gets the worktrees line, left uncommitted.
    def project_gitignore
      return unless append_ignores(project_root, [WORKTREES_IGNORE], label: "#{project_root}/.gitignore")
      say "Commit the new #{WORKTREES_IGNORE} line in #{project_root}/.gitignore yourself; the installer never commits in the Project."
    end

    def append_ignores(dir, wanted, label: ".gitignore")
      path = File.join(dir, ".gitignore")
      existing = File.exist?(path) ? File.read(path) : ""
      missing = wanted.reject { |line| existing.lines.map(&:strip).include?(line) }
      return false if missing.empty?
      File.write(path, existing + (existing.empty? || existing.end_with?("\n") ? "" : "\n") + missing.join("\n") + "\n")
      say "  + #{label}: #{missing.join('  ')}"
      true
    end

    # A new alongside Installation becomes a git repo with the install as its
    # first commit, so every `garage-kit update` is reviewable. An existing repo is left alone.
    def first_commit
      top = Garage::Shell.run("git", "rev-parse", "--show-toplevel", cwd: @root, check: false)
      return if top.ok? && File.realpath(top.out.strip) == File.realpath(@root)
      Garage::Shell.run("git", "init", "-q", cwd: @root)
      Garage::Shell.run("git", "add", "--", *kit_files, *project_files, "garage/config.json", VERSION_FILE, ".gitignore", cwd: @root)
      Garage::Shell.run("git", "commit", "-qm", "Install the garage Kit", cwd: @root)
      say "  git init + first commit in #{@root}"
    end

    def labels(config)
      config["labels"].each do |key, name|
        color, description = Garage::Config::LABEL_STYLES.fetch(key, ["EDEDED", ""])
        @gh.call("label", "create", name, "--color", color, "--description", description, "--force")
      end
      say "Labels: #{config['labels'].values.join('  ')}"
    end

    def write_version
      File.write(target(VERSION_FILE), JSON.pretty_generate("version" => VERSION, "files" => kit_files) + "
")
    end
  end
end

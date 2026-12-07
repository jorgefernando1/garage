require "fileutils"
require "json"
require_relative "../kit/garage/lib/garage/config"
require_relative "../kit/garage/lib/garage/shell"

module Kit
  # Installs the Kit into a Project, or updates an installed one.
  # Kit-owned files (everything under kit/) are copied and overwritten on update.
  # Project-owned files (everything under project/, plus garage/config.json)
  # are written once at install and never overwritten. See docs/adr/0001.
  class Installer
    GITIGNORE = ["/garage/jobs/", "/.worktrees/"].freeze
    VERSION_FILE = "garage/.kit-version".freeze
    EXECUTABLE = %r{\Agarage/bin/|\Agarage/checks\.sh\z}

    attr_reader :log

    # `gh` is a callable taking gh arguments and returning stdout; tests fake it.
    # `overrides` are config values written at install instead of the defaults.
    def initialize(kit_root:, project:, gh: nil, overrides: {})
      @kit = File.expand_path(kit_root)
      @project = File.expand_path(project)
      @gh = gh || ->(*args) { Garage::Shell.run("gh", *args, cwd: @project).out }
      @overrides = overrides
      @log = []
    end

    def install
      repo = check_project
      clashes = (kit_files + project_files + ["garage/config.json"]).select { |f| File.exist?(target(f)) }
      raise Garage::Refused, "these files already exist in #{@project}:\n  #{clashes.join("\n  ")}" unless clashes.empty?

      say "Copying"
      kit_files.each { |f| copy(File.join(@kit, "kit", f), f) }
      project_files.each { |f| copy(File.join(@kit, "project", f), f) }
      config = JSON.parse(JSON.generate(Garage::Config::DEFAULTS))
      config["base_branch"] = repo.dig("defaultBranchRef", "name")
      config = Garage::Config.deep_merge(config, @overrides)
      write_config(config)
      say "  + garage/config.json (base_branch #{config['base_branch']})"
      gitignore
      labels(config)
      write_version
      say "Done. In Claude Code, from #{@project}, run:\n\n  /garage setup"
    end

    def update
      version_path = target(VERSION_FILE)
      raise Garage::Refused, "#{@project} has no #{VERSION_FILE}; install the Kit first" unless File.exist?(version_path)
      old_files = JSON.parse(File.read(version_path))["files"]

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
      say "Review and commit the changes:\n\n#{Garage::Shell.run('git', 'status', '--short', cwd: @project).out}"
    end

    private

    def say(line) = @log << line
    def target(f) = File.join(@project, f)

    def files_under(dir)
      base = File.join(@kit, dir)
      Dir.glob("**/*", File::FNM_DOTMATCH, base: base)
         .select { |f| File.file?(File.join(base, f)) }
         .sort
    end

    def kit_files = @kit_files ||= files_under("kit")
    def project_files = @project_files ||= files_under("project")

    def check_project
      top = Garage::Shell.run("git", "rev-parse", "--show-toplevel", cwd: @project, check: false)
      raise Garage::Refused, "#{@project} isn't the root of a git repository" unless top.ok? && File.realpath(top.out.strip) == File.realpath(@project)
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

    def gitignore
      path = target(".gitignore")
      existing = File.exist?(path) ? File.read(path) : ""
      missing = GITIGNORE.reject { |line| existing.lines.map(&:strip).include?(line) }
      return if missing.empty?
      File.write(path, existing + (existing.empty? || existing.end_with?("\n") ? "" : "\n") + missing.join("\n") + "\n")
      say "  + .gitignore: #{missing.join('  ')}"
    end

    def labels(config)
      config["labels"].each do |key, name|
        color, description = Garage::Config::LABEL_STYLES.fetch(key, ["EDEDED", ""])
        @gh.call("label", "create", name, "--color", color, "--description", description, "--force")
      end
      say "Labels: #{config['labels'].values.join('  ')}"
    end

    def write_version
      commit = Garage::Shell.run("git", "rev-parse", "HEAD", cwd: @kit, check: false)
      dirty = !Garage::Shell.run("git", "status", "--porcelain", "kit", cwd: @kit, check: false).out.strip.empty?
      File.write(target(VERSION_FILE), JSON.pretty_generate(
        "commit" => commit.ok? ? commit.out.strip : nil, "dirty" => dirty, "files" => kit_files
      ) + "\n")
    end
  end
end

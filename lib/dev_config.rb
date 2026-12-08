require "json"
require_relative "../kit/garage/lib/garage"

module Kit
  # Settings for developing the Kit: where the dummy Project lives and how
  # `bin/dev verify` runs it. `dev.json` is committed with defaults;
  # `dev.local.json` is per machine (gitignored) and wins over it. Both are
  # read from the main checkout, so a Job's worktree sees the same settings.
  module DevConfig
    DEFAULTS = {
      "dummy_path" => "../garage-dummy",
      "dummy_remote" => nil,
      "installation_config" => {},
      "verify" => { "scenarios" => [], "timeout_minutes" => 20, "claude_args" => [] }
    }.freeze

    # The main checkout, even from one of its worktrees.
    def self.main_root(kit_root)
      common = Garage::Shell.run("git", "rev-parse", "--path-format=absolute", "--git-common-dir", cwd: kit_root, check: false)
      common.ok? ? File.dirname(common.out.strip) : File.expand_path(kit_root)
    end

    def self.load(kit_root)
      root = main_root(kit_root)
      config = [File.join(root, "dev.json"), File.join(kit_root, "dev.json"), File.join(root, "dev.local.json")].uniq.reduce(DEFAULTS) do |acc, file|
        File.exist?(file) ? Garage::Config.deep_merge(acc, read(file)) : acc
      end
      config.merge("dummy_path" => File.expand_path(config["dummy_path"], root))
    end

    def self.read(file)
      JSON.parse(File.read(file))
    rescue JSON::ParserError => e
      raise Garage::Refused, "#{File.basename(file)} is not valid JSON: #{e.message}"
    end
  end
end

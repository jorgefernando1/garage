require "json"

module Garage
  # garage/config.json holds the Installation's settings. DEFAULTS has every
  # setting the Kit knows about: a missing key falls back to its default, and
  # `garage-kit update` writes new keys into the Project's file.
  module Config
    DEFAULTS = {
      "base_branch" => "main",
      "max_rounds" => 3,
      "labels" => {
        "queue" => "garage",
        "idea" => "idea",
        "rough_idea" => "garage:rough-idea",
        "needs_info" => "garage:needs-info",
        "needs_human" => "garage:needs-human",
        "review_me" => "garage:review-me"
      },
      "models" => {
        "intake" => "sonnet",
        "spec-writer" => "sonnet",
        "builder" => "sonnet"
      },
      # Which reviewers a Job gets. `when` is `always` or a surface intake can
      # flag; `models` maps intake's risk to the reviewer's model. `enabled`
      # false skips it; a missing `enabled` means true.
      "reviewers" => {
        "code" => {
          "when" => "always",
          "enabled" => true,
          "models" => { "low" => "haiku", "medium" => "sonnet", "high" => "sonnet" }
        },
        "security" => {
          "when" => "security",
          "enabled" => true,
          "models" => { "low" => "sonnet", "medium" => "sonnet", "high" => "sonnet" }
        },
        "adversarial" => {
          "when" => "always",
          "enabled" => false,
          "models" => { "low" => "sonnet", "medium" => "sonnet", "high" => "sonnet" }
        },
        "ux" => {
          "when" => "ui",
          "enabled" => false,
          "models" => { "low" => "sonnet", "medium" => "sonnet", "high" => "sonnet" }
        },
        "ui" => {
          "when" => "ui",
          "enabled" => false,
          "models" => { "low" => "haiku", "medium" => "sonnet", "high" => "sonnet" }
        }
      },
      "protected_paths" => ["garage/checks.sh", "garage/config.json"],
      # The GitHub login the garage acts as. Nil means not set.
      "bot" => nil,
      # Logins whose comments and PR reviews the garage trusts. Nil means the `gh` login.
      "operators" => nil,
      # The Project checkout: absolute, or relative to the garage/ folder that
      # holds this file. `..` is an in-project Installation; an alongside one
      # points elsewhere.
      "project" => ".."
    }.freeze

    # Settings a Project replaces as a whole: its entries are its own. To switch a
    # reviewer off, set `enabled` to false.
    WHOLE = %w[reviewers].freeze

    LABEL_STYLES = {
      "queue" => ["5319E7", "Build this with the garage"],
      "idea" => ["C5DEF5", "Shaped in an idea session, not queued yet"],
      "rough_idea" => ["BFD4F2", "Captured quickly, not shaped yet"],
      "needs_info" => ["FBCA04", "The garage asked the author a question"],
      "needs_human" => ["D93F0B", "The garage is stuck and needs a decision"],
      "review_me" => ["0E8A16", "The garage handed over a PR for review"]
    }.freeze

    def self.load(path)
      project = File.exist?(path) ? JSON.parse(File.read(path)) : {}
      deep_merge(DEFAULTS, project)
    end

    # The Project checkout of the Installation at `root` (the folder holding garage/).
    def self.project_root(root, config = nil)
      config ||= load(File.join(root, "garage", "config.json"))
      File.expand_path(config["project"], File.join(File.expand_path(root), "garage"))
    end

    def self.deep_merge(base, override, path = nil)
      base.merge(override) do |key, a, b|
        whole = WHOLE.include?([path, key].compact.join("."))
        a.is_a?(Hash) && b.is_a?(Hash) && !whole ? deep_merge(a, b, [path, key].compact.join(".")) : b
      end
    end

    # Returns [config with missing default keys added, dotted paths of the added keys].
    # Existing values are never changed. Missing reviewers are added disabled.
    def self.add_missing(config, defaults = DEFAULTS, path = nil)
      added = []
      result = config.dup
      defaults.each do |key, value|
        key_path = [path, key].compact.join(".")
        if !result.key?(key)
          result[key] = value
          added << key_path
        elsif key_path == "reviewers" && result[key].is_a?(Hash)
          result[key] = result[key].dup
          value.each do |name, reviewer|
            next if result[key].key?(name)
            result[key][name] = reviewer.merge("enabled" => false)
            added << "reviewers.#{name}"
          end
        elsif value.is_a?(Hash) && result[key].is_a?(Hash) && !WHOLE.include?(key_path)
          result[key], nested = add_missing(result[key], value, key_path)
          added.concat(nested)
        end
      end
      [result, added]
    end
  end
end

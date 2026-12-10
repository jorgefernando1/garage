require_relative "../kit/garage/lib/garage/shell"

module Kit
  # Bumps the Kit's version: rewrites lib/kit/version.rb, commits it and tags
  # the commit. Local only; nothing leaves the checkout.
  module Release
    KINDS = %w[patch minor major].freeze
    VERSION_FILE = File.join("lib", "kit", "version.rb").freeze
    LINE = /^(\s*VERSION = ")(\d+)\.(\d+)\.(\d+)(")/

    # Returns the new version. Refuses, changing nothing, unless the bump is safe.
    def self.bump(kind, root:)
      raise Garage::Refused, "kind must be one of #{KINDS.join(', ')}" unless KINDS.include?(kind)
      raise Garage::Refused, "the working tree is not clean" unless git(root, "status", "--porcelain").out.strip.empty?
      branch = git(root, "branch", "--show-current").out.strip
      raise Garage::Refused, "releases are cut on main, not #{branch.empty? ? 'a detached HEAD' : branch}" unless branch == "main"

      path = File.join(root, VERSION_FILE)
      text = File.read(path)
      match = text.match(LINE) or raise Garage::Refused, "no VERSION = \"x.y.z\" line in #{VERSION_FILE}"
      major, minor, patch = match.captures[1..3].map(&:to_i)
      major, minor, patch = case kind
                            when "major" then [major + 1, 0, 0]
                            when "minor" then [major, minor + 1, 0]
                            else [major, minor, patch + 1]
                            end
      version = "#{major}.#{minor}.#{patch}"
      raise Garage::Refused, "tag v#{version} already exists" if git(root, "rev-parse", "-q", "--verify", "refs/tags/v#{version}", check: false).ok?

      head = git(root, "rev-parse", "HEAD").out.strip
      begin
        File.write(path, text.sub(LINE) { "#{$1}#{version}#{$5}" })
        git(root, "add", VERSION_FILE)
        git(root, "commit", "-qm", "Bump version to #{version}", "--", VERSION_FILE)
        git(root, "tag", "-a", "v#{version}", "-m", "Version #{version}")
      rescue Garage::Refused
        git(root, "reset", "-q", "--hard", head) # the tree was clean, so this undoes only the bump
        raise
      end
      version
    end

    def self.git(root, *args, check: true) = Garage::Shell.run("git", *args, cwd: root, check: check)
  end
end

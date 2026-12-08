require_relative "test_helper"

# This repo is its own Project, so the installed copy of the Kit at its root
# must match kit/. Run `bin/install --update .` after changing kit/.
class SelfInstallTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__)

  def test_the_installed_copy_matches_the_kit
    kit = File.join(ROOT, "kit")
    stale = Dir.glob("**/*", File::FNM_DOTMATCH, base: kit).select { |f| File.file?(File.join(kit, f)) }.reject do |f|
      File.exist?(File.join(ROOT, f)) && FileUtils.compare_file(File.join(kit, f), File.join(ROOT, f))
    end
    assert_empty stale, "run `bin/install --update .` and commit; out of date or missing at the repo root:\n  #{stale.join("\n  ")}"
  end
end

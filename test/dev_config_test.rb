require_relative "test_helper"
require_relative "../lib/dev_config"

class DevConfigTest < Minitest::Test
  def setup
    @tmp = Dir.mktmpdir("garage-devcfg")
    @main = File.join(@tmp, "main")
    FileUtils.mkdir_p(@main)
    Garage::Shell.run("git", "init", "-q", "-b", "main", cwd: @main)
    Garage::Shell.run("git", "commit", "-q", "--allow-empty", "-m", "x", cwd: @main)
  end

  def teardown = FileUtils.rm_rf(@tmp)

  def write(dir, name, hash) = File.write(File.join(dir, name), JSON.generate(hash))

  def test_defaults_when_there_are_no_files
    c = Kit::DevConfig.load(@main)
    assert_equal File.expand_path("../garage-dummy", @main), c["dummy_path"]
    assert_nil c["dummy_remote"]
  end

  def test_local_overrides_committed_and_merges_deeply
    write(@main, "dev.json", "dummy_remote" => "a", "verify" => { "timeout_minutes" => 5, "scenarios" => ["x"] })
    write(@main, "dev.local.json", "dummy_remote" => "b", "verify" => { "timeout_minutes" => 9 })
    c = Kit::DevConfig.load(@main)
    assert_equal "b", c["dummy_remote"]
    assert_equal 9, c.dig("verify", "timeout_minutes")
    assert_equal ["x"], c.dig("verify", "scenarios")
  end

  def test_a_worktree_reads_local_settings_and_resolves_the_path_from_the_main_checkout
    write(@main, "dev.local.json", "dummy_remote" => "mine", "dummy_path" => "../elsewhere")
    tree = File.join(@main, ".worktrees", "job")
    Garage::Shell.run("git", "worktree", "add", "-q", "-b", "job", tree, cwd: @main)
    write(tree, "dev.json", "verify" => { "scenarios" => ["from-the-job"] })
    c = Kit::DevConfig.load(tree)
    assert_equal "mine", c["dummy_remote"]
    assert_equal File.expand_path("../elsewhere", @main), c["dummy_path"]
    assert_equal ["from-the-job"], c.dig("verify", "scenarios")
  end

  def test_invalid_json_names_the_file
    File.write(File.join(@main, "dev.json"), "{")
    error = assert_raises(Garage::Refused) { Kit::DevConfig.load(@main) }
    assert_match(/dev\.json/, error.message)
  end
end

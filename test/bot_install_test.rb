require "minitest/autorun"
require "fileutils"

# The garage skill's /garage bot-install section: the text the agent follows.
class GarageBotInstallTest < Minitest::Test
  SKILL = File.expand_path("../kit/.claude/skills/garage/SKILL.md", __dir__)

  def skill_lines
    File.readlines(SKILL, chomp: true)
  end

  def test_usage_line_exists
    assert skill_lines.any? { |line| line.start_with?("/garage bot-install ") }
  end

  def test_frontmatter_names_the_command
    closing = skill_lines.each_index.find { |i| i.positive? && skill_lines[i] == "---" }
    frontmatter = skill_lines[0...closing]
    assert frontmatter.any? { |line| line.include?("/garage bot-install") }
  end

  def test_section_comes_after_setup
    setup = skill_lines.index("## /garage setup")
    bot_install = skill_lines.index("## /garage bot-install")
    assert setup, "missing ## /garage setup"
    assert bot_install, "missing ## /garage bot-install"
    assert_operator bot_install, :>, setup
  end

  def test_section_gives_the_token_path_and_permissions
    text = File.read(SKILL)
    assert_includes text, "~/.config/garage/token"
    assert_includes text, "chmod 600"
    assert_includes text, "GARAGE_BOT_TOKEN_FILE"
  end

  def test_section_runs_the_bot_login_check
    assert_includes File.read(SKILL), "garage/bin/as-bot --force gh api user --jq .login"
  end

  def test_section_says_the_token_is_never_requested_or_written
    assert_match(/never asks/, File.read(SKILL))
  end
end

# as-bot: optional Bot, loud failure once `bot` is configured.
class AsBotTest < Minitest::Test
  AS_BOT = File.expand_path("../kit/garage/bin/as-bot", __dir__)

  def run_as_bot(config, *args, token_file: "/nonexistent/token", env: { "GARAGE_BOT_EMAIL" => "bot@example.test" })
    require "tmpdir"
    require "open3"
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "garage/bin"))
      FileUtils.cp(AS_BOT, File.join(dir, "garage/bin/as-bot"))
      File.write(File.join(dir, "garage/config.json"), config)
      Open3.capture3({ "GARAGE_BOT_TOKEN_FILE" => token_file }.merge(env), File.join(dir, "garage/bin/as-bot"), *args)
    end
  end

  def test_runs_the_command_as_is_when_bot_is_unset
    out, _err, status = run_as_bot('{"bot": null}', "echo", "hi")
    assert status.success?
    assert_equal "hi\n", out
  end

  def test_runs_the_command_as_is_when_config_has_no_bot_key
    out, _err, status = run_as_bot("{}", "echo", "hi")
    assert status.success?
    assert_equal "hi\n", out
  end

  def test_fails_loudly_when_bot_is_set_and_token_is_missing
    out, err, status = run_as_bot('{"bot": "garage-bot"}', "echo", "hi")
    refute status.success?
    assert_empty out
    assert_includes err, "bot is set"
  end

  def test_force_checks_the_token_even_when_bot_is_unset
    _out, err, status = run_as_bot("{}", "--force", "echo", "hi")
    refute status.success?
    assert_includes err, "no token"
  end

  def test_no_email_is_baked_into_the_script
    refute_match(/\d+\+[\w-]+@users\.noreply/, File.read(AS_BOT))
  end

  def test_fails_when_the_email_cannot_be_looked_up
    Dir.mktmpdir do |dir|
      token = File.join(dir, "token")
      File.write(token, "t\n")
      _out, err, status = run_as_bot('{"bot": "garage-bot"}', "echo", "hi", token_file: token,
                                     env: { "GARAGE_BOT_EMAIL" => "", "PATH" => "/nonexistent:/usr/bin:/bin" })
      refute status.success?
      assert_includes err, "GARAGE_BOT_EMAIL"
    end
  end

  def test_passes_the_bot_token_to_the_command
    require "tmpdir"
    Dir.mktmpdir do |dir|
      token = File.join(dir, "token")
      File.write(token, "secret-token\n")
      out, _err, status = run_as_bot('{"bot": "garage-bot"}', "sh", "-c", "echo $GH_TOKEN", token_file: token)
      assert status.success?
      assert_equal "secret-token\n", out
    end
  end
end

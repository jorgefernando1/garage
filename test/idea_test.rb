require "minitest/autorun"
require "yaml"

# The garage skill's /garage idea text: SKILL.md routes to rough-idea.md, which the
# agent reads only for the idea commands.
class GarageIdeaTest < Minitest::Test
  SKILL = File.expand_path("../kit/.claude/skills/garage/SKILL.md", __dir__)
  IDEA = File.expand_path("../kit/.claude/skills/garage/rough-idea.md", __dir__)
  README = File.expand_path("../README.md", __dir__)
  GLOSSARY = File.expand_path("../GLOSSARY.md", __dir__)

  def skill_lines
    File.readlines(SKILL, chomp: true)
  end

  def idea_text
    File.read(IDEA)
  end

  def test_idea_skill_directory_is_deleted
    refute File.exist?(File.expand_path("../kit/.claude/skills/idea", __dir__)), "/idea skill still present"
  end

  def test_frontmatter_lists_both_idea_forms
    closing = skill_lines.each_index.find { |i| i.positive? && skill_lines[i] == "---" }
    description = YAML.safe_load(skill_lines[0...closing].join("\n"))["description"]
    assert_includes description, "/garage idea <rough idea>"
    assert_includes description, "/garage idea #<n>"
  end

  def test_usage_block_has_both_idea_lines
    assert_equal 2, skill_lines.count { |line| line.start_with?("/garage idea ") }
    assert skill_lines.any? { |line| line.start_with?("/garage idea <rough idea>") }
    assert skill_lines.any? { |line| line.start_with?("/garage idea #<n>") }
  end

  def test_skill_routes_idea_to_its_file_after_bot_install_and_before_guardrails
    bot_install = skill_lines.index("## /garage bot-install")
    idea = skill_lines.index("## /garage idea")
    guardrails = skill_lines.index("## Guardrails")
    assert bot_install, "missing ## /garage bot-install"
    assert idea, "missing ## /garage idea"
    assert guardrails, "missing ## Guardrails"
    assert_operator idea, :>, bot_install
    assert_operator idea, :<, guardrails
    assert_includes skill_lines[idea...guardrails].join("\n"), ".claude/skills/garage/rough-idea.md"
  end

  def test_idea_text_is_not_in_the_skill
    refute_includes File.read(SKILL), "shape it now or later"
  end

  def test_summary_then_later_then_now
    text = idea_text
    question = text.index("shape it now or later")
    later = text.index("## Later")
    now = text.index("## Now")
    assert question, "missing the shape it now or later question"
    assert later, "missing the Later path"
    assert now, "missing the Now path"
    assert_operator question, :<, later
    assert_operator later, :<, now
    assert_equal 1, text.scan("shape it now or later").size
  end

  def test_later_path_files_the_rough_idea_label
    assert_operator idea_text.scan("garage:rough-idea").size, :>=, 2
  end

  def test_section_does_not_offer_to_build_now
    refute_includes idea_text, "build it now"
    refute_includes File.read(SKILL), "build it now"
  end

  def test_section_checks_the_bot_and_gives_the_notice
    assert_includes idea_text, "garage/bin/as-bot gh api user --jq .login 2>/dev/null"
    assert_includes idea_text, "No bot available: using your gh login."
  end

  def test_section_has_the_temp_file_rule
    assert_includes idea_text, "mktemp"
    assert_includes idea_text, "never put the idea, title or body in a shell command string"
  end

  def test_no_idea_skill_reference_is_left
    refute_match(%r{(?<![\w/])/idea\b}, File.read(SKILL))
    refute_match(%r{(?<![\w/])/idea\b}, idea_text)
    refute_match(%r{(?<![\w/])/idea\b}, File.read(README))
    refute_match(%r{(?<![\w/])/idea\b}, File.read(GLOSSARY))
  end

  def test_glossary_defines_rough_idea
    assert_includes File.read(GLOSSARY), "**Rough idea**:"
    assert_includes File.read(GLOSSARY), "garage:rough-idea"
  end

  def test_offers_the_epic_under_keep_it_buildable
    text = idea_text
    buildable = text.index("**Keep it buildable.**")
    assert buildable, "missing Keep it buildable"
    assert_operator text.index("Epic, or first slice only?"), :>, buildable
    assert_includes text, "This applies in\n     **Rework** too."
  end

  def test_epic_label_check_comes_before_the_plan
    text = idea_text
    check = text.index("`garage:epic`\n   is not there")
    assert check, "missing the garage:epic label check"
    assert_operator check, :<, text.index("Propose the Slice list")
    assert_operator check, :<, text.index("make a plan file")
  end

  def test_epic_is_filed_with_the_epic_script
    text = idea_text
    assert_includes text, "garage/bin/epic file"
    assert_includes text, "should this be two Epics?"
    assert_includes text, 'Epic: #{{epic}}'
    assert_includes text, 'Depends on #{{slice:<k>}}'
  end

  def test_epic_plan_text_never_goes_in_a_shell_string
    assert_includes idea_text, "never put plan text in a shell command string"
  end

  def test_rework_refuses_an_epic
    assert_includes idea_text, "Reworking an Epic with Slices is not supported yet (#25)."
  end

  def test_epic_failure_is_not_retried
    assert_includes idea_text, "Do not retry, delete,"
  end

  def test_glossary_and_readme_mention_the_epic_path
    assert_includes File.read(GLOSSARY), "ends by filing one Issue, or an Epic with its Slices."
    assert_includes File.read(README), "Epic with Slices labeled garage"
  end
end

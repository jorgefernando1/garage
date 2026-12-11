require "minitest/autorun"

# The garage skill's /garage setup text: what setup may write into the Project.
class GarageSetupSkillTest < Minitest::Test
  SKILL = File.expand_path("../kit/.claude/skills/garage/SKILL.md", __dir__)

  def setup_section
    File.read(SKILL)[/^## \/garage setup\n.*?(?=^## )/m]
  end

  def test_alongside_setup_never_writes_agents_or_claude_md_in_the_project
    text = setup_section.gsub(/\s+/, " ")
    assert_includes text, "For an alongside Installation, setup does not create or edit any file in the Project (no `AGENTS.md`, no `CLAUDE.md`)"
    assert_includes text, "in the Installation's `garage/project.md`"
    assert_includes text, "The only Project file change an alongside setup may leave is the `/.worktrees/` line"
    refute_includes text, "write only the setup and checks advice there"
  end

  def test_in_project_setup_asks_before_creating_agents_md
    text = setup_section.gsub(/\s+/, " ")
    assert_includes text, "if neither, ask the user before creating `AGENTS.md`"
  end

  def test_setup_fills_and_shows_the_ui_files_section
    text = setup_section.gsub(/\s+/, " ")
    assert_includes text, "Fill `## UI files` from the Project's stack"
    assert_includes text, "Show the user, `## UI files` included"
  end
end

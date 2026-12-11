require "minitest/autorun"

# The starter project.md and the UX and UI reviewer prompts.
class UiReviewersTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__)

  def test_the_starter_project_md_has_an_empty_ui_files_section
    section = File.read(File.join(ROOT, "project/garage/project.md"))[/^## UI files\n(.*?)(?=^## )/m, 1]
    refute_nil section
    refute_match(%r{^\s*[-*]|/}, section.gsub(/\(.*?\)/m, ""))
    assert_operator File.read(File.join(ROOT, "project/garage/project.md")).index("## Security hot spots"), :<, File.read(File.join(ROOT, "project/garage/project.md")).index("## UI files")
  end

  %w[ux ui].each do |name|
    define_method("test_reviewer_#{name}_prompt") do
      text = File.read(File.join(ROOT, "kit/.claude/agents/reviewer-#{name}.md"))
      assert_includes text, "name: reviewer-#{name}\n"
      assert_includes text, "## UI files"
      assert_includes text, "VERDICT: PASS"
      assert_includes text, "no UI changes"
      assert_includes text, "nothing was verified visually"
      assert_includes text, "review-#{name}.md"
    end
  end

  def test_intake_describes_the_ui_surface
    text = File.read(File.join(ROOT, "kit/.claude/agents/intake.md"))
    assert_includes text, "`ui`"
    assert_includes text, "## UI files"
  end
end

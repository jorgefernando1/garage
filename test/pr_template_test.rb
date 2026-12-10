require "minitest/autorun"

# The garage's draft PR body template. The builder fills it when it opens the PR.
class PrTemplateTest < Minitest::Test
  TEMPLATE = File.expand_path("../kit/garage/pr-template.md", __dir__)
  HEADINGS = [
    "## Summary",
    "## Important files",
    "## Risks",
    "## How I know it works",
    "## Testing steps",
    "## Acceptance criteria",
    "## Not covered"
  ].freeze

  def test_template_exists
    assert File.file?(TEMPLATE), "missing #{TEMPLATE}"
  end

  def test_first_line_closes_the_issue
    assert_equal "Closes #<issue>", File.readlines(TEMPLATE, chomp: true).first
  end

  def test_headings_are_exactly_the_required_seven_in_order
    headings = File.readlines(TEMPLATE, chomp: true).grep(/\A## /)
    assert_equal HEADINGS, headings
  end
end

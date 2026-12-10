require_relative "test_helper"

class GemspecTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__)

  def spec = @spec ||= Dir.chdir(ROOT) { Gem::Specification.load("garage-kit.gemspec") }

  def test_metadata
    assert_equal "garage-kit", spec.name
    assert_equal Kit::VERSION, spec.version.to_s
    assert_empty spec.runtime_dependencies
    assert spec.required_ruby_version.satisfied_by?(Gem::Version.new("3.2.0"))
    refute spec.required_ruby_version.satisfied_by?(Gem::Version.new("3.1.0"))
    assert_equal ["garage-kit"], spec.executables
    assert_equal "exe", spec.bindir
  end

  def test_files
    files = spec.files
    ["exe/garage-kit", "lib/installer.rb", "lib/kit/version.rb",
     "kit/.claude/skills/garage/SKILL.md", "project/garage/checks.sh"].each { |f| assert_includes files, f }
    files.each { |f| refute_match(%r{\A(test|docs|dummy|bin)/}, f) }
  end
end

require_relative "lib/kit/version"

Gem::Specification.new do |spec|
  spec.name = "garage-kit"
  spec.version = Kit::VERSION
  spec.summary = "A kit that turns rough ideas into shaped GitHub issues, and labeled issues into pull requests, using Claude Code agents"
  spec.authors = ["garage"]
  spec.required_ruby_version = ">= 3.2"

  spec.files = %w[exe lib kit project].flat_map do |dir|
    Dir.glob("#{dir}/**/*", File::FNM_DOTMATCH).select { |f| File.file?(f) }
  end.sort
  spec.bindir = "exe"
  spec.executables = ["garage-kit"]
end

require "open3"

module Factory
  # A refused command or transition. Its message says why, for the orchestrator.
  class Refused < StandardError; end

  module Shell
    Result = Struct.new(:out, :err, :status) do
      def ok? = status.success?
    end

    def self.run(*cmd, cwd: Dir.pwd, check: true, stdin: nil)
      out, err, status = Open3.capture3(*cmd, chdir: cwd.to_s, stdin_data: stdin.to_s)
      if check && !status.success?
        raise Refused, "`#{cmd.join(' ')}` failed: #{(err.strip.empty? ? out : err).strip}"
      end
      Result.new(out, err, status)
    end
  end
end

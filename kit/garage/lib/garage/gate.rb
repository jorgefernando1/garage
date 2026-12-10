require "json"
require_relative "config"
require_relative "shell"

module Garage
  # Does a job's branch pass the Project's checks? Runs the Installation's
  # garage/checks.sh inside the job's worktree (in the Project), so a branch can't change the
  # checks it is judged by, and fails a branch that modifies or deletes a file
  # matching `protected_paths` (fnmatch patterns where `*` also matches `/`).
  class Gate
    TAIL = 80

    Result = Struct.new(:verdict, :exit_code, :seconds, :protected, :commit) do
      def pass? = verdict == "PASS"
    end

    def initialize(root:, config: nil)
      @root = File.expand_path(root)
      @config = config || Config.load(File.join(@root, "garage", "config.json"))
    end

    def run(job_id)
      job = JSON.parse(File.read(File.join(@root, "garage", "jobs", job_id, "job.json")))
      raise Refused, "#{job_id} hasn't started a build round" if job["round"] < 1
      worktree = job["worktree"]
      commit = Shell.run("git", "rev-parse", "HEAD", cwd: worktree).out.strip
      protected = protected_changes(worktree)
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      res = Shell.run("bash", File.join(@root, "garage", "checks.sh"), cwd: worktree, check: false)
      seconds = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).to_i
      code = res.status.exitstatus
      result = Result.new(code.zero? && protected.empty? ? "PASS" : "FAIL", code, seconds, protected, commit)
      write(File.join(@root, "garage", "jobs", job_id, "round-#{job['round']}"), result, res.out + res.err)
      result
    end

    private

    def protected_changes(worktree)
      diff = Shell.run("git", "diff", "--name-status", "origin/#{@config['base_branch']}...HEAD", cwd: worktree).out
      diff.lines.filter_map do |line|
        status, old = line.chomp.split("\t")
        next if status.start_with?("A")
        "#{status[0]} #{old}" if @config["protected_paths"].any? { |p| File.fnmatch(p, old, File::FNM_DOTMATCH) }
      end
    end

    def write(dir, r, log)
      File.write(File.join(dir, "checks.log"), log)
      tail = log.rstrip.lines.last(TAIL).join
      File.write(File.join(dir, "checks.md"), <<~MD)
        GATE: #{r.verdict}
        COMMIT: #{r.commit}

        ## Summary
        - checks.sh #{r.exit_code.zero? ? 'passed' : "failed with exit #{r.exit_code}"} in #{r.seconds}s
        - Protected paths: #{r.protected.empty? ? 'none changed' : "changed: #{r.protected.join(', ')}"}
        - Commit #{r.commit[0, 7]}

        ## checks.sh
        Exit #{r.exit_code} in #{r.seconds}s. Last #{TAIL} lines of checks.log:

        ```
        #{tail.rstrip}
        ```
      MD
    end
  end
end

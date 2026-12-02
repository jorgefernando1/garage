require "time"
require_relative "pipeline"

module Factory
  # What /factory run should do with each labeled issue, and the summary table.
  class Queue
    Row = Struct.new(:action, :issue, :job, :stage, :note) do
      def to_s = [action, issue, job || "-", stage || "-", note].join("\t")
    end

    def initialize(pipeline)
      @p = pipeline
    end

    # Rows in the order to start them. `resume` and `new` rows fit the free
    # slot; the rest show as `hold` until the running job finishes.
    def rows
      sweep_merged
      jobs = @p.all_jobs.to_h { |j| [j["issue"], j] }
      issues = @p.github.queued_issues(@p.labels["queue"]).sort_by { |i| i["number"] }
      running, startable, other = [], [], []

      issues.each do |issue|
        n = issue["number"]
        job = jobs[n]
        case job&.dig("stage")
        when nil then startable << Row.new("new", n, nil, nil, issue["title"])
        when "needs-info"
          if @p.replied?(@p.github.issue(n))
            startable << Row.new("resume", n, job["id"], job["stage"], "the author replied")
          else
            other << Row.new("wait", n, job["id"], job["stage"], "waiting for the author")
          end
        when "handed-over"
          if @p.changes_requested?(job)
            startable << Row.new("resume", n, job["id"], job["stage"], "you reviewed PR ##{job['pr']}")
          else
            other << Row.new("wait", n, job["id"], job["stage"], "review PR ##{job['pr']}: merge it, or submit a review")
          end
        when "needs-human"
          other << Row.new("wait", n, job["id"], job["stage"], "read needs-human.md, then give feedback or reject")
        when "rejected"
          other << Row.new("skip", n, job["id"], job["stage"], "rejected; delete factory/jobs/#{job['id']} to retry")
        when "merged"
          other << Row.new("skip", n, job["id"], job["stage"], "merged")
        else
          running << Row.new("resume", n, job["id"], job["stage"], "round #{job['round']}")
        end
      end

      open = issues.map { |i| i["number"] }
      jobs.each do |n, job|
        next if open.include?(n) || (TERMINAL + WAITING).include?(job["stage"])
        other << Row.new("skip", n, job["id"], job["stage"], "the issue is closed or no longer labeled #{@p.labels['queue']}")
      end

      slots = CONCURRENCY - @p.running.size
      started = startable.map do |row|
        next row.tap { slots -= 1 } if slots.positive?
        Row.new("hold", row.issue, row.job, row.stage, "a job is already running")
      end
      running + started + other
    end

    def summary(jobs)
      rows = [%w[job issue stage round pr time]]
      jobs.each do |j|
        rows << [j["id"], "##{j['issue']}", j["stage"], j["round"].to_s,
                 j["pr"] ? "##{j['pr']}" : "-", elapsed(j)]
      end
      widths = rows.transpose.map { |col| col.map(&:length).max }
      rows.map { |r| r.zip(widths).map { |c, w| c.ljust(w) }.join("  ").rstrip }.join("\n")
    end

    private

    # A job is done once its PR is merged on GitHub, by the user or anyone.
    def sweep_merged
      @p.all_jobs.each do |job|
        next if TERMINAL.include?(job["stage"]) || job["pr"].nil?
        next unless @p.github.pr_state(job["pr"]) == "MERGED"
        @p.save(@p.advance(@p.sync(job), "merged"))
      end
    end

    def elapsed(job)
      finish = job["ended"] ? Time.parse(job["ended"]) : Time.now.utc
      minutes = ((finish - Time.parse(job["started"])) / 60).to_i
      minutes >= 60 ? format("%dh%02dm", minutes / 60, minutes % 60) : "#{minutes}m"
    end
  end
end

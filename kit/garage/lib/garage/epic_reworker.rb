require "json"
require_relative "shell"
require_relative "epic_text"
require_relative "pipeline"

module Garage
  # Reworks an Epic that already has Slices from a plan: adds Slices, edits Slices
  # that have no Job, closes or drops Slices, then rebuilds the Epic's checklist.
  # It validates the whole plan against live state before any write, then writes in
  # a fixed order and stops at the first failure without deleting, rolling back or
  # retrying anything. Plan text is data: it only ever reaches `gh` as arguments (or
  # stdin for `job reject`). Job state is only ever written by garage/bin/job.
  class EpicReworker
    EPIC_LABEL = EpicText::EPIC_LABEL
    QUEUE_LABEL = EpicText::QUEUE_LABEL
    HEADING = EpicText::HEADING
    PLACEHOLDER = EpicText::PLACEHOLDER
    EXISTING = /\A#(\d+)\z/

    Issue = Struct.new(:role, :number, :title, :steps)

    def initialize(github:, root:, out: $stdout, job_runner: nil)
      @github = github
      @root = root
      @out = out
      @job_runner = job_runner || ->(number, reason) {
        Shell.run(File.join(root, "garage", "bin", "job"), "reject", number.to_s, cwd: root, stdin: reason)
      }
    end

    def rework(plan_text)
      check_plan(parse(plan_text))
      read_state
      validate_state
      @issues = []
      @created = {}
      @labeled = []
      @phase = "step 1 (creating Slices)"
      @out.puts "epic #{@epic_issue['url'] || "##{@epic_number}"} #{@epic_issue['title']}"
      @epic_tracked = track("epic", @epic_number, @epic_issue["title"])
      create_slices
      attach_slices
      apply_edits
      apply_closes
      write_checklist
      label_slices
      @out.puts "Start the work with /garage run."
    rescue Refused => e
      raise if @issues.nil?
      raise Refused, failure_report(e)
    end

    private

    def refuse(message) = raise(Refused, "plan refused, nothing written: #{message}")

    def list(numbers) = numbers.uniq.sort.map { |n| "##{n}" }.join(", ")

    # ---- plan shape ----------------------------------------------------------

    def parse(text)
      plan = JSON.parse(text)
      refuse("the plan must be a JSON object") unless plan.is_a?(Hash)
      plan
    rescue JSON::ParserError => e
      refuse("the plan is not valid JSON: #{e.message.lines.first.to_s.strip}")
    end

    def check_plan(plan)
      epic = plan["epic"]
      refuse("epic must be an object") unless epic.is_a?(Hash)
      refuse("epic.number must be a positive integer") unless positive?(epic["number"])
      refuse("epic.body must be a string") if epic.key?("body") && !epic["body"].is_a?(String)
      @epic_number = epic["number"]
      @epic_body = epic["body"]

      @add = array(plan, "add")
      @edit = array(plan, "edit")
      @close = array(plan, "close")
      @add.each_with_index do |s, i|
        refuse("add #{i} must be an object") unless s.is_a?(Hash)
        check_title("add #{i} title", s["title"])
        refuse("add #{i} body must be a string") unless s["body"].is_a?(String)
        check_blockers("add #{i}", s, i)
      end
      @edit.each_with_index do |e, i|
        refuse("edit #{i} must be an object") unless e.is_a?(Hash)
        refuse("edit #{i} issue must be a positive integer") unless positive?(e["issue"])
        refuse("edit #{i} needs blocked_by or body") unless e.key?("blocked_by") || e.key?("body")
        refuse("edit #{i} body must be a string") if e.key?("body") && !e["body"].is_a?(String)
        check_blockers("edit ##{e['issue']}", e, nil)
      end
      @close.each_with_index do |c, i|
        refuse("close #{i} must be an object") unless c.is_a?(Hash)
        refuse("close #{i} issue must be a positive integer") unless positive?(c["issue"])
        refuse("close ##{c['issue']} reason must be a non-empty string") unless c["reason"].is_a?(String) && !c["reason"].strip.empty?
        refuse("close ##{c['issue']} drop_job must be true or false") if c.key?("drop_job") && ![true, false].include?(c["drop_job"])
      end
      @add_order = build_order
      check_all_placeholders
    end

    def positive?(value) = value.is_a?(Integer) && value > 0

    def array(plan, key)
      value = plan.fetch(key, [])
      refuse("#{key} must be an array") unless value.is_a?(Array)
      value
    end

    def check_title(name, title)
      refuse("#{name} must be a non-empty single-line string") unless title.is_a?(String) && !title.strip.empty? && !title.match?(/[\r\n]/)
    end

    def check_blockers(name, entry, own_index)
      return unless entry.key?("blocked_by")
      blockers = entry["blocked_by"]
      refuse("#{name} blocked_by must be an array") unless blockers.is_a?(Array)
      blockers.each do |b|
        if b.is_a?(Integer)
          refuse("#{name} has blocker #{b}, which is out of range") unless b >= 0 && b < @add.size
          refuse("#{name} cannot be blocked by itself") if b == own_index
        elsif b.is_a?(String) && b.match?(EXISTING)
          refuse("#{name} cannot be blocked by itself") if own_index.nil? && b == "##{entry['issue']}"
        else
          refuse("#{name} has a blocker that is not an add index or \"#<n>\": #{b.inspect}")
        end
      end
      refuse("#{name} lists a blocker twice") unless blockers.uniq.size == blockers.size
    end

    # A blocker as a node: [:new, k] for an add index, [:old, n] for an existing Slice.
    def ref(entry)
      entry.is_a?(Integer) ? [:new, entry] : [:old, entry.match(EXISTING)[1].to_i]
    end

    def refs(entry) = entry.fetch("blocked_by", []).map { |b| ref(b) }

    # Dependency order of the added Slices, ties by plan order.
    def build_order
      order = []
      until order.size == @add.size
        i = (0...@add.size).find { |k| !order.include?(k) && (refs(@add[k]).filter_map { |t, v| v if t == :new } - order).empty? }
        refuse("the Slices' blocked_by form a cycle") unless i
        order << i
      end
      order
    end

    def check_all_placeholders
      position = @add_order.each_with_index.to_h
      @add.each_with_index do |s, i|
        check_placeholders("add #{i} body", s["body"]) do |k|
          position[k] < position[i] || refuse("add #{i} body points to Slice #{k}, which is not created before it")
        end
      end
      @edit.each { |e| check_placeholders("edit ##{e['issue']} body", e["body"]) { true } if e["body"] }
      check_placeholders("epic body", @epic_body) { true } if @epic_body
    end

    def check_placeholders(name, body)
      body.scan(PLACEHOLDER).flatten.each do |token|
        next if token == "epic"
        m = token.match(/\Aslice:(\d+)\z/)
        refuse("#{name} has an unknown placeholder {{#{token}}}") unless m && m[1].to_i < @add.size
        yield m[1].to_i
      end
      refuse("#{name} has a stray `{{`") if body.gsub(PLACEHOLDER, "").include?("{{")
    end

    # ---- live state ------------------------------------------------------------

    def read_state
      @epic_issue = @github.issue(@epic_number)
      labels = @epic_issue["labels"].map { |l| l["name"] }
      refuse("##{@epic_number} is not an Epic (no `#{EPIC_LABEL}` label)") unless labels.include?(EPIC_LABEL)
      @subs = @github.sub_issues(@epic_number).to_h do |s|
        [s["number"], { "title" => s["title"], "state" => s["state"], "reason" => s["state_reason"],
                        "blockers" => @github.blocked_by(s["number"]).map { |b| b["number"] }.sort }]
      end
      @jobs = read_jobs
    end

    # Each issue's Job: the highest-named garage/jobs/*/job.json for it.
    def read_jobs
      Dir.glob(File.join(@root, "garage", "jobs", "*", "job.json")).sort.each_with_object({}) do |path, map|
        job = JSON.parse(File.read(path))
        map[job["issue"]] = job
      rescue JSON::ParserError => e
        refuse("cannot read #{path}: #{e.message.lines.first.to_s.strip}")
      end
    end

    def validate_state
      body = @epic_body || @epic_issue["body"].to_s
      refuse("the Epic body needs a `## Slices` heading line") unless body.lines.any? { |l| l.match?(HEADING) }

      edits = @edit.map { |e| e["issue"] }
      closes = @close.map { |c| c["issue"] }
      dupes = edits.tally.select { |_, c| c > 1 }.keys + closes.tally.select { |_, c| c > 1 }.keys + (edits & closes)
      refuse("#{list(dupes)} is listed twice, or both edited and closed") unless dupes.empty?

      named = @add.flat_map { |s| refs(s) } + @edit.flat_map { |e| refs(e) }
      outside = (edits + closes + named.filter_map { |t, v| v if t == :old }).uniq - @subs.keys
      refuse("#{list(outside)} not a sub-issue of Epic ##{@epic_number}") unless outside.empty?

      with_job = edits.select { |n| @jobs[n] }
      refuse("#{list(with_job)} has a Job, so it cannot be edited") unless with_job.empty?

      closed = closes.select { |n| @subs[n]["state"] == "closed" }
      refuse("#{list(closed)} is already closed") unless closed.empty?

      check_closes
      check_cycles
      check_dependents(closes)
    end

    def check_closes
      @close.each do |c|
        n = c["issue"]
        stage = @jobs[n]&.dig("stage")
        if c["drop_job"]
          refuse("##{n} cannot be dropped: it has no Job") unless stage
          refuse("##{n} needs no drop: its Job is already rejected, close it without drop_job") if stage == "rejected"
          refuse("##{n} cannot be dropped: its Job is #{stage}, not waiting on a person") unless WAITING.include?(stage)
        elsif stage && stage != "rejected"
          refuse("##{n} cannot be closed: its Job is #{stage} (only a rejected Job, or a drop of a waiting one, can close)")
        end
      end
    end

    def check_cycles
      edges = {}
      @subs.each { |n, s| edges[[:old, n]] = s["blockers"].map { |b| [:old, b] } }
      @edit.each { |e| edges[[:old, e["issue"]]] = refs(e) if e.key?("blocked_by") }
      @add.each_with_index { |s, i| edges[[:new, i]] = refs(s) }
      state = {}
      visit = lambda do |node|
        return refuse("the blockers across add and edit form a cycle") if state[node] == :open
        return if state[node] == :done
        state[node] = :open
        edges.fetch(node, []).each { |t| visit.call(t) }
        state[node] = :done
      end
      edges.each_key { |node| visit.call(node) }
    end

    # An open Slice that is not closed by the plan must not depend on one that is.
    def check_dependents(closes)
      stuck = []
      @subs.each do |n, s|
        next if s["state"] == "closed" || closes.include?(n)
        edit = @edit.find { |e| e["issue"] == n }
        blockers = edit && edit.key?("blocked_by") ? refs(edit).filter_map { |t, v| v if t == :old } : s["blockers"]
        stuck << n unless (blockers & closes).empty?
      end
      @add.each { |s| stuck << "a new Slice (#{s['title']})" unless (refs(s).filter_map { |t, v| v if t == :old } & closes).empty? }
      refuse("#{stuck.map { |x| x.is_a?(Integer) ? "##{x}" : x }.join(', ')} depends on a Slice the plan closes; re-point it with an edit entry") unless stuck.empty?
    end

    # ---- writes ----------------------------------------------------------------

    def track(role, number, title)
      issue = @issues.find { |i| i.number == number } || Issue.new(role, number, title, []).tap { |i| @issues << i }
      issue
    end

    def numbers
      map = { "epic" => "##{@epic_number}" }
      @created.each { |k, n| map["slice:#{k}"] = "##{n}" }
      map
    end

    def number_of(blocker)
      kind, value = ref(blocker)
      kind == :new ? @created.fetch(value) : value
    end

    def create_slices
      @add_order.each do |k|
        @phase = "step 1 (creating Slice #{k})"
        s = @add[k]
        n = @github.create_issue(s["title"], EpicText.resolve(s["body"], numbers))
        @created[k] = n
        track("add #{k}", n, s["title"]).steps << "created"
        @out.puts "added slice #{k} ##{n} #{s['title']}"
      end
    end

    def attach_slices
      @add_order.each do |k|
        issue = track("add #{k}", @created[k], @add[k]["title"])
        @phase = "step 2 (attaching Slice #{k} to the Epic)"
        @github.add_sub_issue(@epic_number, issue.number)
        issue.steps << "attached"
        blockers = @add[k].fetch("blocked_by", []).map { |b| number_of(b) }
        @phase = "step 2 (setting blocked-by on Slice #{k})"
        @github.set_blocked_by(issue.number, blockers) unless blockers.empty?
        issue.steps << "blocked-by set"
      end
    end

    def apply_edits
      @edit.each do |e|
        n = e["issue"]
        issue = track("edit", n, @subs[n]["title"])
        if e.key?("blocked_by")
          wanted = e["blocked_by"].map { |b| number_of(b) }
          current = @subs[n]["blockers"]
          @phase = "step 3 (removing blocked-by from ##{n})"
          @github.remove_blocked_by(n, current - wanted) unless (current - wanted).empty?
          @phase = "step 3 (setting blocked-by on ##{n})"
          @github.set_blocked_by(n, wanted - current) unless (wanted - current).empty?
          issue.steps << "blocked-by edited"
        end
        @phase = "step 3 (editing the body of ##{n})"
        body = edited_body(e, n)
        next unless body
        @github.edit_body(n, body)
        issue.steps << "edited"
      end
    end

    # The new body of an edited Slice, or nil when it stays as it is.
    def edited_body(edit, number)
      return EpicText.resolve(edit["body"], numbers) if edit.key?("body")
      return unless edit.key?("blocked_by")
      current = @github.issue(number)["body"].to_s
      wanted = edit["blocked_by"].map { |b| "##{number_of(b)}" }
      body = current.lines.filter_map do |l|
        next l unless l.start_with?("Depends on #")
        next if wanted.empty?
        "Depends on #{wanted.join(', ')}#{l.end_with?("\n") ? "\n" : ''}"
      end.join
      body == current ? nil : body
    end

    def apply_closes
      @close.each do |c|
        n = c["issue"]
        job = @jobs[n]
        issue = track("close", n, @subs[n]["title"])
        if c["drop_job"]
          @phase = "step 4 (rejecting the Job of ##{n})"
          @job_runner.call(n, c["reason"])
          issue.steps << "rejected"
        end
        @phase = "step 4 (commenting on ##{n})"
        @github.comment("issue", n, c["reason"])
        issue.steps << "commented"
        @phase = "step 4 (closing ##{n})"
        @github.close_issue(n, "not planned")
        issue.steps << "closed"
        if c["drop_job"]
          pr = job["pr"] ? " (closed PR ##{job['pr']})" : ""
          @out.puts "dropped ##{n} #{@subs[n]['title']}#{pr}"
        else
          @out.puts "closed ##{n} #{@subs[n]['title']}"
        end
      end
    end

    # The checklist is rebuilt from live state, not patched.
    def write_checklist
      @phase = "step 5 (writing the Epic checklist)"
      jobs = read_jobs
      lines = @github.sub_issues(@epic_number).sort_by { |s| s["number"] }.map do |s|
        n = s["number"]
        blockers = @github.blocked_by(n).map { |b| "##{b['number']}" }.sort_by { |b| b[1..].to_i }
        after = blockers.empty? ? "(independent)" : "(after #{blockers.join(', ')})"
        case slice_status(s, jobs[n])
        when :dropped then "- [x] ~~##{n} #{s['title']}~~ (dropped)\n"
        when :merged then "- [x] ##{n} #{s['title']} #{after}\n"
        else "- [ ] ##{n} #{s['title']} #{after}\n"
        end
      end
      before, after = EpicText.split_section(@epic_body || @epic_issue["body"].to_s)
      body = EpicText.resolve(before, numbers) + lines.join + (after.empty? ? "" : "\n") + EpicText.resolve(after, numbers)
      @github.edit_body(@epic_number, body)
      @epic_tracked.steps << "checklist written"
    end

    # The queue's rules: the Job's stage first, else the issue's state and reason.
    def slice_status(sub, job)
      closed = sub["state"] == "closed"
      stage = job&.dig("stage")
      return :dropped if stage == "rejected"
      return :merged if stage == "merged"
      return(closed ? :dropped : :open) if job
      return :open unless closed
      sub["state_reason"].to_s.tr("_", " ") == "completed" ? :merged : :dropped
    end

    def label_slices
      @add_order.each do |k|
        @phase = "step 6 (adding `#{QUEUE_LABEL}` to Slice #{k})"
        @github.edit_labels("issue", @created[k], add: [QUEUE_LABEL])
        track("add #{k}", @created[k], @add[k]["title"]).steps << QUEUE_LABEL
        @labeled << k
      end
    end

    def failure_report(error)
      lines = ["epic: failed at #{@phase}: #{error.message}", "Issues that exist:"]
      @issues.each { |i| lines << "  #{i.role} ##{i.number} #{i.title} (#{i.steps.empty? ? 'untouched' : i.steps.join(', ')})" }
      if @labeled.empty?
        lines << "`#{QUEUE_LABEL}` was not added to any new Slice."
      else
        lines << "`#{QUEUE_LABEL}` was added to new Slices #{@labeled.join(', ')} only."
      end
      rejected = @issues.select { |i| i.steps.include?("rejected") }.map(&:number)
      closed = @issues.select { |i| i.steps.include?("closed") }.map(&:number)
      lines << "Jobs rejected: #{list(rejected)}." unless rejected.empty?
      if closed.empty?
        lines << "Nothing was deleted, closed or retried."
      else
        lines << "Closed as not planned: #{list(closed)}. Nothing was deleted or retried."
      end
      lines.join("\n")
    end
  end
end

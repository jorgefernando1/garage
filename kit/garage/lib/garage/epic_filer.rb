require "json"
require_relative "shell"

module Garage
  # Files an Epic and its Slices from a plan, in a fixed order, and stops at the
  # first failure without deleting or retrying anything. Plan text is data: it
  # only ever reaches GitHub as arguments.
  class EpicFiler
    EPIC_LABEL = "garage:epic".freeze
    QUEUE_LABEL = "garage".freeze
    HEADING = /\A## Slices[ \t]*\r?\n?\z/
    PLACEHOLDER = /\{\{(.*?)\}\}/m

    Issue = Struct.new(:role, :number, :title, :steps)

    def initialize(github:, out: $stdout)
      @github = github
      @out = out
    end

    def file(plan_text)
      plan = parse(plan_text)
      @epic = plan["epic"]
      @slices = plan["slices"]
      @order = validate(plan)
      @issues = []
      @labeled = []
      @phase = "step 1 (the Epic)"
      create_epic
      create_slices
      attach_slices
      write_checklist
      label_slices
    rescue Refused => e
      raise if @issues.nil?
      raise Refused, failure_report(e)
    end

    private

    def parse(text)
      plan = JSON.parse(text)
      refuse("the plan must be a JSON object") unless plan.is_a?(Hash)
      plan
    rescue JSON::ParserError => e
      refuse("the plan is not valid JSON: #{e.message.lines.first.to_s.strip}")
    end

    def refuse(message) = raise(Refused, "plan refused, nothing filed: #{message}")

    def validate(plan)
      epic = plan["epic"]
      refuse("epic must be an object") unless epic.is_a?(Hash)
      refuse("epic.body must be a string") unless epic["body"].is_a?(String)
      if epic.key?("number")
        refuse("epic.number must be a positive integer") unless epic["number"].is_a?(Integer) && epic["number"] > 0
      elsif !epic.key?("title")
        refuse("epic.title is required when epic.number is absent")
      end
      check_title("epic.title", epic["title"]) if epic.key?("title")
      refuse("epic.body needs a `## Slices` heading line") unless epic["body"].lines.any? { |l| l.match?(HEADING) }

      slices = plan["slices"]
      refuse("slices must be a non-empty array") unless slices.is_a?(Array) && !slices.empty?
      slices.each_with_index do |s, i|
        refuse("slice #{i} must be an object") unless s.is_a?(Hash)
        check_title("slice #{i} title", s["title"])
        refuse("slice #{i} body must be a string") unless s["body"].is_a?(String)
        blockers = s.fetch("blocked_by", [])
        refuse("slice #{i} blocked_by must be an array of slice indexes") unless blockers.is_a?(Array)
        blockers.each do |b|
          refuse("slice #{i} has a blocker that is not an integer: #{b.inspect}") unless b.is_a?(Integer)
          refuse("slice #{i} has blocker #{b}, which is out of range") unless b >= 0 && b < slices.size
          refuse("slice #{i} cannot be blocked by itself") if b == i
        end
        refuse("slice #{i} lists a blocker twice") unless blockers.uniq.size == blockers.size
      end

      order = build_order(slices)
      position = order.each_with_index.to_h
      check_placeholders("epic body", epic["body"], slices.size) { true }
      slices.each_with_index do |s, i|
        check_placeholders("slice #{i} body", s["body"], slices.size) do |k|
          position[k] < position[i] || refuse("slice #{i} body points to slice #{k}, which is not created before it")
        end
      end
      order
    end

    def check_title(name, title)
      refuse("#{name} must be a non-empty single-line string") unless title.is_a?(String) && !title.strip.empty? && !title.match?(/[\r\n]/)
    end

    def check_placeholders(name, body, count)
      body.scan(PLACEHOLDER).flatten.each do |token|
        next if token == "epic"
        m = token.match(/\Aslice:(\d+)\z/)
        refuse("#{name} has an unknown placeholder {{#{token}}}") unless m && m[1].to_i < count
        yield m[1].to_i
      end
      refuse("#{name} has a stray `{{`") if body.gsub(PLACEHOLDER, "").include?("{{")
    end

    # Dependency order, ties by plan order.
    def build_order(slices)
      blockers = slices.map { |s| s.fetch("blocked_by", []) }
      order = []
      until order.size == slices.size
        i = (0...slices.size).find { |k| !order.include?(k) && (blockers[k] - order).empty? }
        refuse("the slices' blocked_by form a cycle") unless i
        order << i
      end
      order
    end

    # Plain single-pass substitution; `numbers` maps "epic" / "slice:k" to a number.
    def resolve(text, numbers, unknown: nil)
      text.gsub(PLACEHOLDER) { numbers.fetch(Regexp.last_match(1)) { unknown } || Regexp.last_match(0) }
    end

    def numbers
      map = { "epic" => @epic_issue.number }
      @issues.each { |i| map["slice:#{i.role.split.last}"] = i.number if i.role.start_with?("slice") }
      map.transform_values { |n| "##{n}" }
    end

    def create_epic
      title = @epic["title"]
      if @epic["number"]
        n = @epic["number"]
        @epic_issue = Issue.new("epic", n, title || @github.issue(n)["title"], [])
        @issues << @epic_issue
        @github.edit_title(n, title) if title
        # Slice placeholders are not known yet; the body is resolved in full at step 4.
        @github.edit_body(n, draft(@epic["body"]))
        @epic_issue.steps << "rewritten"
        @github.edit_labels("issue", n, add: [EPIC_LABEL], remove: [QUEUE_LABEL])
        @epic_issue.steps << "labeled #{EPIC_LABEL}"
      else
        n = @github.create_issue(title, draft(@epic["body"]), labels: [EPIC_LABEL])
        @epic_issue = Issue.new("epic", n, title, ["created"])
        @issues << @epic_issue
      end
      @out.puts "epic ##{@epic_issue.number} #{@epic_issue.title}"
    end

    # The Epic body before its Slices exist: known numbers resolved, the rest left as "(pending)".
    def draft(body)
      known = @epic["number"] ? { "epic" => "##{@epic['number']}" } : {}
      resolve(body, known, unknown: "(pending)")
    end

    def create_slices
      @order.each do |k|
        @phase = "step 2 (creating slice #{k})"
        s = @slices[k]
        body = resolve(s["body"], numbers)
        n = @github.create_issue(s["title"], body)
        @issues << Issue.new("slice #{k}", n, s["title"], ["created"])
        @out.puts "slice #{k} ##{n} #{s['title']}"
      end
    end

    def slice_issue(k) = @issues.find { |i| i.role == "slice #{k}" }

    def attach_slices
      @order.each do |k|
        issue = slice_issue(k)
        @phase = "step 3 (attaching slice #{k} to the Epic)"
        @github.add_sub_issue(@epic_issue.number, issue.number)
        issue.steps << "attached"
        blockers = @slices[k].fetch("blocked_by", []).map { |b| slice_issue(b).number }
        @phase = "step 3 (setting blocked-by on slice #{k})"
        @github.set_blocked_by(issue.number, blockers) unless blockers.empty?
        issue.steps << "blocked-by set"
      end
    end

    def write_checklist
      @phase = "step 4 (writing the Epic checklist)"
      lines = @slices.each_index.map do |k|
        issue = slice_issue(k)
        blockers = @slices[k].fetch("blocked_by", []).map { |b| "##{slice_issue(b).number}" }
        "- [ ] ##{issue.number} #{issue.title} #{blockers.empty? ? '(independent)' : "(after #{blockers.join(', ')})"}\n"
      end
      body_lines = @epic["body"].lines
      head = body_lines.index { |l| l.match?(HEADING) }
      tail = body_lines.each_index.find { |i| i > head && body_lines[i].start_with?("## ") } || body_lines.size
      heading = body_lines[head]
      heading += "\n" unless heading.end_with?("\n")
      before = body_lines[0...head].join + heading
      after = body_lines[tail..].join
      section = lines.join + (after.empty? ? "" : "\n")
      body = resolve(before, numbers) + section + resolve(after, numbers)
      @github.edit_body(@epic_issue.number, body)
      @epic_issue.steps << "checklist written"
    end

    def label_slices
      @order.each do |k|
        @phase = "step 5 (adding `#{QUEUE_LABEL}` to slice #{k})"
        issue = slice_issue(k)
        @github.edit_labels("issue", issue.number, add: [QUEUE_LABEL])
        issue.steps << QUEUE_LABEL
        @labeled << k
      end
    end

    def failure_report(error)
      lines = ["epic: failed at #{@phase}: #{error.message}", "Issues that exist:"]
      @issues.each { |i| lines << "  #{i.role} ##{i.number} #{i.title} (#{i.steps.join(', ')})" }
      if @labeled.empty?
        lines << "`#{QUEUE_LABEL}` was not added to any Slice."
      else
        lines << "`#{QUEUE_LABEL}` was added to slices #{@labeled.join(', ')} only."
      end
      lines << "Nothing was deleted, closed or retried."
      lines.join("\n")
    end
  end
end

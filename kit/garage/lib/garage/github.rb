require "json"
require_relative "shell"

module Garage
  # Every GitHub call the scripts make, through the `gh` CLI. Tests swap in a fake.
  class GitHub
    def initialize(cwd)
      @cwd = cwd
    end

    def operator
      @operator ||= gh("api", "user", "--jq", ".login").strip
    end

    def issue(number)
      json("issue", "view", number.to_s, "--json", "number,title,body,author,labels,state,url,comments")
    end

    def queued_issues(label)
      json("issue", "list", "--label", label, "--state", "open", "--limit", "200", "--json", "number,title,labels")
    end

    def comment(kind, number, body)
      gh(kind, "comment", number.to_s, "--body", body)
    end

    def edit_body(number, body)
      gh("issue", "edit", number.to_s, "--body", body)
    end

    def edit_title(number, title)
      gh("issue", "edit", number.to_s, "--title", title)
    end

    # Returns the new issue's number.
    def create_issue(title, body, labels: [])
      args = ["api", "-X", "POST", "repos/{owner}/{repo}/issues", "-f", "title=#{title}", "-f", "body=#{body}"]
      labels.each { |l| args += ["-f", "labels[]=#{l}"] }
      Integer(gh(*args, "--jq", ".number").strip, 10)
    end

    # The sub-issue and blocked-by endpoints take the issue's database id, not its number.
    def add_sub_issue(parent, child)
      gh("api", "-X", "POST", "repos/{owner}/{repo}/issues/#{parent}/sub_issues", "-F", "sub_issue_id=#{issue_id(child)}")
    end

    def set_blocked_by(number, blockers)
      blockers.each do |b|
        gh("api", "-X", "POST", "repos/{owner}/{repo}/issues/#{number}/dependencies/blocked_by", "-F", "issue_id=#{issue_id(b)}")
      end
    end

    def remove_blocked_by(number, blockers)
      blockers.each do |b|
        gh("api", "-X", "DELETE", "repos/{owner}/{repo}/issues/#{number}/dependencies/blocked_by/#{issue_id(b)}")
      end
    end

    def close_issue(number, reason)
      gh("issue", "close", number.to_s, "--reason", reason)
    end

    def edit_labels(kind, number, add: [], remove: [])
      args = [kind, "edit", number.to_s]
      args += ["--add-label", add.join(",")] unless add.empty?
      args += ["--remove-label", remove.join(",")] unless remove.empty?
      gh(*args) if args.size > 3
    end

    def open_prs_for(branch)
      json("pr", "list", "--head", branch, "--state", "open", "--json", "number,url")
    end

    def pr_state(number)
      json("pr", "view", number.to_s, "--json", "state")["state"]
    end

    def pr_draft?(number)
      json("pr", "view", number.to_s, "--json", "isDraft")["isDraft"]
    end

    def pr_ready(number, undo: false)
      gh("pr", "ready", number.to_s, *(undo ? ["--undo"] : []))
    end

    def pr_close(number)
      gh("pr", "close", number.to_s)
    end

    # REST shape: id, user.login, state, body, submitted_at.
    def pr_reviews(number)
      json("api", "repos/{owner}/{repo}/pulls/#{number}/reviews?per_page=100")
    end

    # REST shape: path, line, original_line, body.
    def review_comments(number, review_id)
      json("api", "repos/{owner}/{repo}/pulls/#{number}/reviews/#{review_id}/comments?per_page=100")
    end

    # REST shape of each blocker: number, state ("open"/"closed"), state_reason.
    def blocked_by(number)
      json("api", "repos/{owner}/{repo}/issues/#{number}/dependencies/blocked_by?per_page=100")
        .map { |i| i.slice("number", "state", "state_reason") }
    end

    # REST shape of each sub-issue, kept to: number, title, state ("open"/"closed"), state_reason.
    def sub_issues(epic)
      json("api", "repos/{owner}/{repo}/issues/#{epic}/sub_issues?per_page=100")
        .map { |i| i.slice("number", "title", "state", "state_reason") }
    end

    # The number of the issue's parent (its Epic), or nil when it has none.
    def parent(number)
      json("api", "repos/{owner}/{repo}/issues/#{number}/parent")["number"]
    rescue Refused => e
      raise unless e.message.include?("HTTP 404")
      nil
    end

    private

    AS_BOT = File.expand_path("../../bin/as-bot", __dir__)

    # Every call goes through garage/bin/as-bot: as the bot when `bot` is set in
    # config (and it fails loudly without a token), as the `gh` login otherwise.
    # With a bot, set `operators` so the human still counts.
    def gh(*args)
      Shell.run(AS_BOT, "gh", *args, cwd: @cwd).out
    end

    def issue_id(number)
      Integer(gh("api", "repos/{owner}/{repo}/issues/#{number}", "--jq", ".id").strip, 10)
    end

    def json(*args)
      JSON.parse(gh(*args))
    end
  end
end

require "json"
require_relative "shell"

module Factory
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
      json("issue", "list", "--label", label, "--state", "open", "--limit", "200", "--json", "number,title")
    end

    def comment(kind, number, body)
      gh(kind, "comment", number.to_s, "--body", body)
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

    private

    def gh(*args)
      Shell.run("gh", *args, cwd: @cwd).out
    end

    def json(*args)
      JSON.parse(gh(*args))
    end
  end
end

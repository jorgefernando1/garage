module Garage
  # Epic body text rules shared by EpicFiler and EpicReworker.
  module EpicText
    EPIC_LABEL = "garage:epic".freeze
    QUEUE_LABEL = "garage".freeze
    HEADING = /\A## Slices[ \t]*\r?\n?\z/
    PLACEHOLDER = /\{\{(.*?)\}\}/m

    # Plain single-pass substitution; `numbers` maps "epic" / "slice:k" to a number.
    def self.resolve(text, numbers, unknown: nil)
      text.gsub(PLACEHOLDER) { numbers.fetch(Regexp.last_match(1)) { unknown } || Regexp.last_match(0) }
    end

    # The body split around its `## Slices` section: [text up to and including the heading, text after the section].
    # The section runs from the heading to the next `## ` heading or the end.
    def self.split_section(body)
      body_lines = body.lines
      head = body_lines.index { |l| l.match?(HEADING) }
      tail = body_lines.each_index.find { |i| i > head && body_lines[i].start_with?("## ") } || body_lines.size
      heading = body_lines[head]
      heading += "\n" unless heading.end_with?("\n")
      [body_lines[0...head].join + heading, body_lines[tail..].join]
    end
  end
end

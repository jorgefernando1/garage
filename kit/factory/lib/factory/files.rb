module Factory
  # Reading the files agents and scripts write. Each starts with a header:
  # `KEY: value` lines (or one bare verdict line) up to the first blank line.
  module Files
    module_function

    def first_line(path)
      File.exist?(path) ? File.read(path).lines.first.to_s.strip : nil
    end

    def header(path)
      fields = {}
      File.read(path).each_line do |line|
        break if line.strip.empty?
        key, _, value = line.partition(":")
        fields[key.strip.upcase] = value.strip
      end
      fields
    end

    # Everything after the header block.
    def body(path)
      File.read(path).split(/\n\s*\n/, 2)[1].to_s.strip
    end

    # The body of a `## heading` section, or nil.
    def section(path, heading)
      text = File.read(path)
      match = text.match(/^## #{Regexp.escape(heading)}\n(.*?)(?=^## |\z)/m)
      match && match[1].strip
    end

    def quote(text)
      text = text.to_s.strip
      text = "(empty)" if text.empty?
      text.lines.map { |line| "> #{line.chomp}".rstrip }.join("\n")
    end
  end
end

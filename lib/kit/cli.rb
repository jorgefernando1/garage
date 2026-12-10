require "optparse"
require_relative "version"
require_relative "../installer"

module Kit
  # The `garage-kit` command. `run` returns the exit status so tests can call it.
  class CLI
    KIT_ROOT = File.expand_path("../..", __dir__)

    USAGE = <<~TEXT.freeze
      Usage:
        garage-kit install [--project PATH] [DIR]   install the Kit into DIR (default: the current folder)
                                                    in-project: DIR is the Project's root
                                                    alongside: DIR is a separate Installation folder (created if
                                                    missing) and --project PATH is the Project it works on
        garage-kit update [--force] [DIR]           overwrite Kit-owned files in the Installation at DIR (default:
                                                    the current folder); refuses a downgrade unless --force
        garage-kit version                          print the Kit version
        garage-kit help                             print this usage
    TEXT

    def initialize(argv, out: $stdout, err: $stderr)
      @argv = argv.dup
      @out = out
      @err = err
    end

    def run
      command = @argv.shift
      case command
      when "install" then install
      when "update" then update
      when "version" then no_arguments { @out.puts VERSION }
      when "help", "-h", "--help" then no_arguments { @out.print USAGE }
      else usage_error(command ? "unknown command #{command}" : "no command")
      end
    rescue OptionParser::ParseError => e
      usage_error(e.message)
    end

    private

    def install
      project = nil
      args = parse { |o| o.on("--project PATH") { |v| project = v } }
      return usage_error("expected at most one DIR") if args.size > 1
      dir = args.first || Dir.pwd
      installer =
        if project then Installer.new(kit_root: KIT_ROOT, installation: dir, project: project)
        else Installer.new(kit_root: KIT_ROOT, project: dir)
        end
      refusable(installer) { installer.install }
    end

    def update
      force = false
      args = parse { |o| o.on("--force") { force = true } }
      return usage_error("expected at most one DIR") if args.size > 1
      installer = Installer.new(kit_root: KIT_ROOT, project: args.first || Dir.pwd)
      refusable(installer) { installer.update(force: force) }
    end

    def parse
      parser = OptionParser.new { |o| yield o }
      parser.parse(@argv)
    end

    def refusable(installer)
      yield
      @out.puts installer.log
      0
    rescue Garage::Refused => e
      @out.puts installer.log
      @err.puts "garage-kit: #{e.message}"
      1
    end

    def no_arguments
      return usage_error("unexpected arguments: #{@argv.join(' ')}") unless @argv.empty?
      yield
      0
    end

    def usage_error(message)
      @err.puts "garage-kit: #{message}", USAGE
      2
    end
  end
end

# Reads an untrusted file in a child process and returns
# { text:, pages:, image_pages: } or { error: code }.
#
# The child (script/read_knowledge_file.rb) gets none of our secrets, at most
# MAX_MEMORY of memory and MAX_SECONDS of time. A file made to explode kills
# only the child, and the text of the file never goes to the log.
class Crm::Knowledge::IsolatedReader
  SCRIPT = Rails.root.join('script/read_knowledge_file.rb').to_s
  MAX_SECONDS = 60
  MAX_MEMORY = 1.gigabyte
  MAX_OUTPUT = 8.megabytes
  GEMS = %w[pdf-reader rubyzip nokogiri csv].freeze
  ENV_KEYS = %w[PATH LD_LIBRARY_PATH GEM_HOME GEM_PATH TZ].freeze

  def initialize(path, kind)
    @path = path.to_s
    @kind = kind
  end

  def read
    Tempfile.create('knowledge-text', encoding: 'UTF-8') do |output|
      status = run(output)
      next { error: 'too_slow' } if status == :timeout

      parse(File.read(output.path, encoding: 'UTF-8'), status)
    end
  end

  private

  def run(output)
    pid = Process.spawn(environment, RbConfig.ruby, *load_path, SCRIPT, @path, @kind,
                        unsetenv_others: true, pgroup: true, in: File::NULL, out: output, err: File::NULL,
                        rlimit_cpu: MAX_SECONDS, rlimit_as: MAX_MEMORY, rlimit_fsize: MAX_OUTPUT, rlimit_core: 0)
    wait(pid)
  ensure
    stop(pid) unless pid.nil? || @finished
  end

  def wait(pid)
    deadline = now + MAX_SECONDS
    while now < deadline
      if Process.wait(pid, Process::WNOHANG)
        @finished = true
        return $CHILD_STATUS
      end
      sleep 0.05
    end
    :timeout
  end

  def stop(pid)
    Process.kill('KILL', pid)
    Process.wait(pid)
  rescue Errno::ESRCH, Errno::ECHILD
    nil
  end

  # A child stopped by a limit leaves no answer.
  def parse(json, status)
    return { error: status.termsig ? 'too_slow' : 'too_heavy' } if json.blank? || !status.success?

    JSON.parse(json, symbolize_names: true)
  rescue JSON::ParserError
    { error: 'too_heavy' }
  end

  def environment
    ENV.to_h.slice(*ENV_KEYS).merge('LANG' => 'C.UTF-8')
  end

  def load_path
    gem_paths.flat_map { |path| ['-I', path] }
  end

  # Only the gems that read files, with what they depend on.
  def gem_paths
    pending = GEMS.dup
    specs = {}
    while (name = pending.shift)
      spec = Gem.loaded_specs[name]
      next if spec.nil? || specs.key?(name)

      specs[name] = spec
      pending.concat(spec.runtime_dependencies.map(&:name))
    end
    specs.values.flat_map(&:full_require_paths)
  end

  def now
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end

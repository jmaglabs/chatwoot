# Runs one command on an untrusted file. The child gets none of our secrets, and
# at most the memory, the time and the size of files given here: a file made to
# explode kills only the child.
#
#   LimitedProcess.new(seconds:, memory:, file_size:).run('command', 'argument', out: file)
#   => Process::Status, or :timeout
class Crm::Knowledge::LimitedProcess
  ENV_KEYS = %w[PATH LD_LIBRARY_PATH GEM_HOME GEM_PATH TZ].freeze

  def initialize(seconds:, memory:, file_size:)
    @seconds = seconds
    @limits = { rlimit_cpu: seconds, rlimit_as: memory, rlimit_fsize: file_size, rlimit_core: 0 }
  end

  def run(*command, out: File::NULL)
    pid = Process.spawn(environment, *command, unsetenv_others: true, pgroup: true, in: File::NULL, out: out, err: File::NULL, **@limits)
    wait(pid)
  ensure
    stop(pid) unless pid.nil? || @finished
  end

  private

  def wait(pid)
    deadline = now + @seconds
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

  def environment
    ENV.to_h.slice(*ENV_KEYS).merge('LANG' => 'C.UTF-8')
  end

  def now
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end

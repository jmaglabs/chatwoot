# Reads an untrusted file in a child process and returns
# { text:, pages:, image_pages: } or { error: code }.
#
# The child (script/read_knowledge_file.rb) runs in a Crm::Knowledge::LimitedProcess,
# and the text of the file never goes to the log.
class Crm::Knowledge::IsolatedReader
  SCRIPT = Rails.root.join('script/read_knowledge_file.rb').to_s
  MAX_SECONDS = 60
  MAX_MEMORY = 1.gigabyte
  MAX_OUTPUT = 8.megabytes
  GEMS = %w[pdf-reader rubyzip nokogiri csv].freeze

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
    Crm::Knowledge::LimitedProcess.new(seconds: MAX_SECONDS, memory: MAX_MEMORY, file_size: MAX_OUTPUT)
                                  .run(RbConfig.ruby, *load_path, SCRIPT, @path, @kind, out: output)
  end

  # A child stopped by a limit leaves no answer.
  def parse(json, status)
    return { error: status.termsig ? 'too_slow' : 'too_heavy' } if json.blank? || !status.success?

    JSON.parse(json, symbolize_names: true)
  rescue JSON::ParserError
    { error: 'too_heavy' }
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
end

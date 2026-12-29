# One PDF of the customer as the AI reads it: its text or, when it has none (a
# scan, a receipt saved as a picture), its first pages as pictures. The file is only
# opened in child processes with limits. Raises Crm::Ai::MediaError when it cannot be read.
class Crm::Ai::PdfFile
  MAX_BYTES = 15.megabytes
  # About 4 pages full of text: enough to know what it is about, at a small cost.
  MAX_CHARS = 12_000
  CONTENT_TYPE = 'application/pdf'.freeze
  SIGNATURE = '%PDF-'.freeze
  # The signature may come after a few other bytes.
  SIGNATURE_WITHIN = 1_024
  # Of Crm::Knowledge::FileReader. With any other problem the pages are tried as pictures.
  REFUSED = { 'password' => 'pdf_password', 'too_many_pages' => 'pdf_too_long', 'too_long' => 'pdf_too_long' }.freeze

  RENDER = %w[pdftoppm -jpeg -jpegopt quality=85].freeze
  RENDER_LIMITS = { seconds: 30, memory: 1.gigabyte, file_size: 20.megabytes }.freeze

  # Also asked before the file is downloaded.
  def self.check_size!(size)
    raise Crm::Ai::MediaError, 'pdf_too_big' if size.to_i > MAX_BYTES
  end

  def initialize(bytes)
    @bytes = bytes.to_s.b
    self.class.check_size!(@bytes.bytesize)
    raise Crm::Ai::MediaError, 'pdf_unreadable' unless @bytes.byteslice(0, SIGNATURE_WITHIN).include?(SIGNATURE)
  end

  # { 'text', 'pages', 'cut', 'image_pages' (pages whose pictures were not read) }, or { 'scan' => true }.
  def content
    read = with_path { |path| Crm::Knowledge::IsolatedReader.new(path, 'pdf').read }
    raise Crm::Ai::MediaError, REFUSED[read[:error]] if REFUSED.key?(read[:error])
    return { 'scan' => true } if read[:error] || read[:text].blank?

    { 'text' => read[:text].first(MAX_CHARS), 'cut' => read[:text].length > MAX_CHARS, 'pages' => read[:pages], 'image_pages' => read[:image_pages] }
  end

  # The first pages, each one a Crm::Ai::Photo.
  def pictures(limit)
    pages = with_path { |path| render(path, limit) }
    raise Crm::Ai::MediaError, 'pdf_unreadable' if pages.empty?

    pages.map { |bytes| Crm::Ai::Photo.ready(bytes) }
  rescue Crm::Ai::MediaError
    raise Crm::Ai::MediaError, 'pdf_unreadable'
  end

  private

  def render(path, limit)
    Dir.mktmpdir('pdf-pages') do |folder|
      Crm::Knowledge::LimitedProcess.new(**RENDER_LIMITS).run(*RENDER, '-scale-to', Crm::Ai::Photo::MAX_SIDE.to_s, '-f', '1', '-l', limit.to_s,
                                                              path, File.join(folder, 'page'))
      # Named page-01.jpg, page-02.jpg... A page cut by a limit is not a picture any more: it is refused above.
      Dir.glob(File.join(folder, '*.jpg')).map { |page| File.binread(page) }
    end
  rescue SystemCallError => e
    Rails.logger.warn("CRM AI PDF not rendered: #{e.class}")
    []
  end

  def with_path
    Tempfile.create(['customer', '.pdf'], binmode: true) do |file|
      file.write(@bytes)
      file.flush
      yield file.path
    end
  end
end

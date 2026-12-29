# The PDFs of a conversation, for one answer of an agent (part of Crm::AiAgents::Media).
# The text is kept with the message, so a PDF is opened once; the pages of a scan
# are turned into pictures again when an answer needs them.
class Crm::AiAgents::MediaPdfs
  # In attachment.meta: Crm::Ai::PdfFile#content.
  CONTENT = 'pdf_content'.freeze
  MAX_PDFS = 3
  # PDFs from before the last answer that still go along.
  OLDER_PDFS = 2
  # Pages as pictures in one answer, of all the PDFs.
  MAX_PICTURES = 5
  IS_PDF = <<~SQL.squish.freeze
    LOWER(attachments.extension) = 'pdf' OR EXISTS (
      SELECT 1 FROM active_storage_attachments files JOIN active_storage_blobs blobs ON blobs.id = files.blob_id
      WHERE files.record_type = 'Attachment' AND files.record_id = attachments.id AND files.name = 'file' AND blobs.content_type = '#{Crm::Ai::PdfFile::CONTENT_TYPE}'
    )
  SQL

  def self.among(attachments)
    attachments.where(file_type: :file).where(IS_PDF)
  end

  def self.pdf?(attachment)
    return false unless attachment.file_type == 'file'

    attachment.extension.to_s.casecmp?('pdf') || (attachment.file.attached? && attachment.file.blob.content_type == Crm::Ai::PdfFile::CONTENT_TYPE)
  end

  # pictures: { attachment id => [Crm::Ai::Photo] }, kept between the agents of the same turn.
  def initialize(agent:, older:, fresh:, pictures:)
    @agent = agent
    @fresh = fresh
    @chosen = (older.last(OLDER_PDFS) + fresh).last(MAX_PDFS)
    @pictures = pictures
    @files = {}
  end

  # Code of Crm::Ai::MediaError, or nil. The newest one first: it gets more of the pictures.
  def problem
    return unless @agent.read_pdfs?

    @chosen.reverse.each_with_index do |pdf, index|
      read(pdf, @chosen.size - index - 1)
    rescue Crm::Ai::MediaError => e
      return e.code if @fresh.include?(pdf)
    end
    nil
  end

  # True when a file was opened now: time passed since the turn began.
  def opened?
    @files.any?
  end

  # What was read stays readable for an agent that does not open PDFs, like the text of an audio.
  def readable?(pdf)
    @agent.read_pdfs? || text(pdf).present?
  end

  # For one message: [lines of Crm::AiAgents::MediaText, pages of the scans]
  def lines_and_pages(files)
    [files.map { |pdf| line(pdf) }, files.flat_map { |pdf| pictures_of(pdf) }]
  end

  private

  def line(pdf)
    return Crm::AiAgents::MediaText::PDF_NOT_READ unless @chosen.include?(pdf)

    Crm::AiAgents::MediaText.pdf(pdf.file.filename.to_s, text(pdf), pictures_of(pdf).size)
  end

  def pictures_of(pdf)
    @agent.read_pdfs? && @chosen.include?(pdf) ? Array(@pictures[pdf.id]) : []
  end

  # waiting: PDFs still to read. Each one keeps at least one picture.
  def read(pdf, waiting)
    return unless (content_of(pdf) || keep(pdf, file(pdf).content))['scan']
    raise Crm::Ai::MediaError, 'pdf_scan' unless Crm::AiAgents::Media.model_sees_images?(@agent)

    @pictures[pdf.id] ||= file(pdf).pictures(MAX_PICTURES - used - waiting)
  end

  def used
    @chosen.sum { |pdf| Array(@pictures[pdf.id]).size }
  end

  def text(pdf)
    content = content_of(pdf)
    content if content && content['text'].present?
  end

  def content_of(pdf)
    pdf.meta.to_h[CONTENT]
  end

  def file(pdf)
    @files[pdf.id] ||= Crm::Ai::PdfFile.new(Crm::AiAgents::MediaDownload.call(pdf, Crm::Ai::PdfFile, 'pdf_unreadable'))
  end

  def keep(pdf, content)
    pdf.update_column(:meta, pdf.meta.to_h.merge(CONTENT => content)) # rubocop:disable Rails/SkipsModelValidations
    content
  end
end

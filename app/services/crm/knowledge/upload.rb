# Checks a file sent to the knowledge base before it is stored: type (by the
# extension and by the first bytes, not by what the browser says) and size. The
# deep check happens while reading it, in the child process.
class Crm::Knowledge::Upload
  CONTENT_TYPES = {
    'pdf' => 'application/pdf',
    'docx' => 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'xlsx' => 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'csv' => 'text/csv', 'txt' => 'text/plain', 'md' => 'text/plain'
  }.freeze
  HEAD = 1024
  ZIP = "PK\x03\x04".b
  OTHER_TEXT_STARTS = ['%PDF-', 'PK', '{\rtf'].freeze
  MAX_NAME = 200

  def initialize(upload)
    @upload = upload
  end

  # nil when the file is accepted.
  def error
    return :file_missing unless @upload.respond_to?(:original_filename)
    return :file_type unless CrmKnowledgeFile::KINDS.include?(kind)
    return :file_big if @upload.size > CrmKnowledgeFile::MAX_SIZE
    return :file_empty if @upload.size.to_i < 1

    :file_mismatch unless content_matches?
  end

  # The bytes go up before the row exists: the reader, in another process, takes
  # the row as soon as it is saved.
  def save(account, user, subject: nil)
    file = account.crm_knowledge_files.new(name: name, kind: kind, byte_size: @upload.size, created_by: user, subject: subject)
    return file unless file.valid?

    blob = ActiveStorage::Blob.create_and_upload!(
      io: @upload.tempfile, filename: name, content_type: CONTENT_TYPES.fetch(kind), identify: false
    )
    file.file.attach(blob)
    blob.purge_later unless file.save
    file
  end

  # Without control and invisible characters (one of them turns "exe.pdf" around
  # on the screen).
  def name
    @name ||= begin
      base = File.basename(@upload.original_filename.to_s.scrub('').tr('\\', '/')).gsub(/[\p{Cntrl}\p{Cf}]/, '').strip
      extension = File.extname(base)
      "#{File.basename(base, extension).first(MAX_NAME)}#{extension}"
    end
  end

  private

  def kind
    @kind ||= File.extname(name).delete('.').downcase
  end

  def content_matches?
    case kind
    when 'pdf' then head.include?('%PDF-')
    # An Office file with password is an OLE container: the reader explains it.
    when 'docx', 'xlsx' then head.start_with?(ZIP, Crm::Knowledge::OfficePackage::OLE_SIGNATURE)
    else text_head?
    end
  end

  def text_head?
    return true if Crm::Knowledge::PlainText::BOMS.key?(head[0, 2])

    head.exclude?("\0") && !head.start_with?(*OTHER_TEXT_STARTS)
  end

  def head
    @head ||= File.binread(@upload.tempfile.path, HEAD).to_s
  end
end

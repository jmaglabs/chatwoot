# Turns the bytes of a knowledge base file into plain text.
#
# The file is untrusted, so this code and its neighbours (PdfText, DocxText,
# XlsxText, OfficePackage, PlainText) run only inside the limited child process
# of Crm::Knowledge::IsolatedReader, never in the web or Sidekiq process. That
# process does not load Rails: plain Ruby only here.
#
# A file that cannot be used raises Unreadable with a code; the screen explains
# each code. Long text is never cut: it fails and asks for smaller files.
class Crm::Knowledge::FileReader
  class Unreadable < StandardError
    attr_reader :code

    def initialize(code)
      @code = code
      super
    end
  end

  MAX_CHARS = 500_000
  UNKNOWN_GLYPHS = /[\u25AF\uFFFD\uE000-\uF8FF]/
  MAX_UNKNOWN_SHARE = 0.3

  def self.read(path, kind)
    result = reader(path, kind).read
    text = clean(result[:text])
    raise Unreadable, 'empty' unless text.match?(/[[:alnum:]]/)
    raise Unreadable, 'garbled' if text.scan(UNKNOWN_GLYPHS).size > text.length * MAX_UNKNOWN_SHARE

    check_length(text.length)
    { pages: nil, image_pages: nil }.merge(result, text: text)
  end

  def self.reader(path, kind)
    case kind
    when 'pdf' then Crm::Knowledge::PdfText.new(path)
    when 'docx' then Crm::Knowledge::DocxText.new(path)
    when 'xlsx' then Crm::Knowledge::XlsxText.new(path)
    when 'csv' then Crm::Knowledge::PlainText.new(path, table: true)
    when 'txt', 'md' then Crm::Knowledge::PlainText.new(path)
    else raise Unreadable, 'wrong_type'
    end
  end

  def self.check_length(length)
    raise Unreadable, 'too_long' if length > MAX_CHARS
  end

  def self.clean(text)
    text.encode('UTF-8', invalid: :replace, undef: :replace).unicode_normalize(:nfc)
        .gsub(/\r\n?/, "\n").gsub(/[^\P{Cntrl}\n\t]/, '').gsub(/[ \t\u00A0]+$/, '').gsub(/\n{3,}/, "\n\n").strip
  end
end

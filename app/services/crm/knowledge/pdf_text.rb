# Text of a PDF, page by page. Runs in the child process only (see FileReader).
#
# A page that has an image and almost no text is a scan: a file made only of
# them fails, and a mixed file tells how many pages could not be read.
class Crm::Knowledge::PdfText
  MAX_PAGES = 300
  MIN_PAGE_LETTERS = 10

  def initialize(path)
    require 'pdf-reader'
    @path = path
  end

  def read
    reader = PDF::Reader.new(@path)
    raise unreadable('too_many_pages') if reader.page_count > MAX_PAGES

    texts = read_pages(reader)
    raise unreadable('scanned') if @image_pages.positive? && texts.empty?

    { text: texts.join("\n\n"), pages: reader.page_count, image_pages: @image_pages }
  rescue PDF::Reader::EncryptedPDFError
    raise unreadable('password')
  end

  private

  def read_pages(reader)
    @image_pages = 0
    length = 0
    reader.pages.filter_map do |page|
      text = page_text(page)
      length += text.length
      Crm::Knowledge::FileReader.check_length(length)
      next text unless scan?(page, text)

      @image_pages += 1
      nil
    end
  end

  # The gem keeps the layout with long runs of spaces: two are enough to tell
  # the columns apart.
  def page_text(page)
    page.text.gsub(/[ \t]+$/, '').gsub(/^[ \t]+/, '').gsub(/[ \t]{3,}/, '  ').strip
  end

  def scan?(page, text)
    text.scan(/[[:alnum:]]/).size < MIN_PAGE_LETTERS && page.xobjects.any?
  end

  def unreadable(code)
    Crm::Knowledge::FileReader::Unreadable.new(code)
  end
end

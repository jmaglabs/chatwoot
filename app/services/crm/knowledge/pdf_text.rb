# Text of a PDF, page by page. Runs in the child process only (see FileReader).
#
# A page that is a picture with almost no text is a scan. Scanning apps stamp
# their name on every page ("Digitalizado com ..."), so a line that repeats on
# those pages does not count as text. A file made only of scans fails, and a
# mixed file tells how many pages could not be read.
class Crm::Knowledge::PdfText
  MAX_PAGES = 300
  # Letters a page needs when it has a picture: any picture, and one that takes
  # at least PICTURE_SHARE of the page.
  MIN_LETTERS = 10
  MIN_LETTERS_ON_PICTURE = 100
  PICTURE_SHARE = 0.25
  # No stamp has so much text: pages alike, such as the copies of one form.
  MAX_STAMP_LETTERS = 300

  # Alike on the pages of a catalog once the numbers are ignored, but never a stamp.
  PRICE = /[$€£]|\d,\d{2}(?!\d)/

  Page = Struct.new(:text, :picture_share, :own_text) do
    def picture?
      picture_share >= PICTURE_SHARE && letters(text) < MAX_STAMP_LETTERS
    end

    def scan?
      picture_share.positive? && own_letters < (picture? ? MIN_LETTERS_ON_PICTURE : MIN_LETTERS)
    end

    # The stamps only tell whether the page is a scan. With any text of its own
    # the page is kept whole: a line that looks like a stamp may be a price.
    def useful_text
      own_text.empty? ? '' : text
    end

    def own_letters
      letters(own_text)
    end

    private

    def letters(string)
      string.scan(/[[:alnum:]]/).size
    end
  end

  def initialize(path)
    require 'pdf-reader'
    @path = path
  end

  def read
    reader = PDF::Reader.new(@path)
    raise unreadable('too_many_pages') if reader.page_count > MAX_PAGES

    pages = read_pages(reader)
    mark_stamps(pages)
    raise unreadable('scanned') if only_scans?(pages)

    { text: pages.map(&:useful_text).reject(&:empty?).join("\n\n"), pages: pages.size, image_pages: pages.count(&:scan?) }
  rescue PDF::Reader::EncryptedPDFError
    raise unreadable('password')
  end

  private

  def read_pages(reader)
    receiver = Class.new(PDF::Reader::PageTextReceiver) { include Crm::Knowledge::PdfPictures }
    length = 0
    reader.pages.map do |page|
      current = receiver.new
      page.walk(current)
      text = tidy(current.content)
      Crm::Knowledge::FileReader.check_length(length += text.length)
      Page.new(text, current.picture_share, text)
    end
  end

  # The gem keeps the layout with long runs of spaces: two are enough to tell
  # the columns apart.
  def tidy(text)
    text.gsub(/[ \t]+$/, '').gsub(/^[ \t]+/, '').gsub(/[ \t]{3,}/, '  ').strip
  end

  # A stamp is a line on more than half of the pages that are pictures, whatever
  # the numbers in it ("Página 2 de 5").
  def mark_stamps(pages)
    pictures = pages.select(&:picture?)
    counts = pictures.flat_map { |page| page.text.lines.filter_map { |line| line_key(line) }.uniq }.tally
    enough = [2, (pictures.size / 2) + 1].max
    stamps = counts.select { |_, count| count >= enough }
    pictures.each { |page| page.own_text = page.text.lines.reject { |line| stamps.key?(line_key(line)) }.join.strip }
  end

  # None for a price, which is never a stamp.
  def line_key(line)
    return if line.match?(PRICE)

    line.downcase.gsub(/\d+/, '0').gsub(/[[:space:]]+/, ' ').strip
  end

  # A catalog with a photo and a short line on each page has text to tell, all
  # pages together, and no scan has a price in its text.
  def only_scans?(pages)
    return false if pages.any? { |page| page.scan? ? page.text.match?(PRICE) : !page.text.empty? }

    pages.any?(&:scan?) && pages.sum(&:own_letters) < MIN_LETTERS_ON_PICTURE
  end

  def unreadable(code)
    Crm::Knowledge::FileReader::Unreadable.new(code)
  end
end

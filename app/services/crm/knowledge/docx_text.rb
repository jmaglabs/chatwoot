# Text of a Word document: paragraphs, tables (one line per row, cells split by
# " | ") and notes. Text someone marked as hidden stays out, like the hidden
# sheets of a workbook. Runs in the child process only (see FileReader).
class Crm::Knowledge::DocxText
  NOTES = %w[word/footnotes.xml word/endnotes.xml].freeze

  def initialize(path)
    @path = path
  end

  def read
    Crm::Knowledge::OfficePackage.new(@path).open do |package|
      parts = [package.main_part('word'), *NOTES]
      { text: parts.map { |part| package.parse(part, handler).text }.join("\n\n") }
    end
  end

  private

  def handler
    Class.new(Crm::Knowledge::OfficePackage.handler_class) { include Crm::Knowledge::DocxText::Collector }.new
  end

  module Collector
    BREAKS = { 'tab' => "\t", 'br' => "\n", 'cr' => "\n" }.freeze
    ENDS = { 'p' => "\n\n", 'tc' => '| ', 'tbl' => "\n" }.freeze

    def text
      @out.to_s
    end

    # `Fallback` repeats the text of a text box for old versions of Word.
    def open_tag(name, attrs)
      @out ||= +''
      mark_hidden(name, attrs)
      @skip = @skip.to_i + 1 if name == 'Fallback'
      return if skipping?

      @rows = @rows.to_i + 1 if name == 'tr'
      @in_text = true if name == 't'
      write(BREAKS[name])
    end

    def close_tag(name)
      @skip -= 1 if name == 'Fallback'
      return if skipping?

      @in_text = false if name == 't'
      write(ENDS[name])
      close_row if name == 'tr'
    end

    def characters(string)
      @out << string if @in_text && !@hidden && !skipping?
    end

    private

    # `vanish` comes before the text of its run; the one of a paragraph mark is
    # outside the runs.
    def mark_hidden(name, attrs)
      @hidden = false if name == 'r'
      @hidden = %w[0 false off].none?(attrs['val']) if name == 'vanish'
    end

    def skipping?
      @skip.to_i.positive?
    end

    # A table row is one line.
    def write(mark)
      return unless mark

      @out << (@rows.to_i.positive? ? mark.tr("\n\t", ' ') : mark)
    end

    def close_row
      @rows -= 1
      @out << "\n"
      tail = @out.rindex("\n", -2).to_i
      line = @out.slice!(tail..)
      @out << line.squeeze(' ').sub(/ ?\| ?\n\z/, "\n")
      Crm::Knowledge::FileReader.check_length(@out.length)
    end
  end
end

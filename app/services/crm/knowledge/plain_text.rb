# Text of .txt, .md and .csv files. Runs in the child process only (see
# FileReader). Files saved by old Windows programs (Excel "CSV") are not UTF-8.
class Crm::Knowledge::PlainText
  BOMS = { "\xFF\xFE".b => 'UTF-16LE', "\xFE\xFF".b => 'UTF-16BE' }.freeze
  SEPARATORS = [';', ',', "\t", '|'].freeze
  MAX_CONTROL_SHARE = 0.02
  # Lines looked at to find the separator.
  SAMPLE = 20

  def initialize(path, table: false)
    @path = path
    @table = table
  end

  def read
    text = decode(File.binread(@path))
    raise Crm::Knowledge::FileReader::Unreadable, 'wrong_type' if binary?(text)

    { text: @table ? table_text(text) : text }
  end

  private

  def decode(bytes)
    encoding = BOMS[bytes[0, 2]]
    return bytes.force_encoding(encoding).encode('UTF-8', invalid: :replace, undef: :replace).delete_prefix("\uFEFF") if encoding

    text = bytes.dup.force_encoding('UTF-8')
    return text.delete_prefix("\uFEFF") if text.valid_encoding?

    bytes.force_encoding('Windows-1252').encode('UTF-8', invalid: :replace, undef: :replace)
  end

  def binary?(text)
    text.include?("\0") || text.count("\u0001-\u0008\u000E-\u001F") > text.length * MAX_CONTROL_SHARE
  end

  def table_text(text)
    require 'csv'
    text = text.gsub(/\r\n?/, "\n")
    # Excel may tell the separator in a first line of its own.
    told = text[/\Asep=(.)\n/i, 1]
    text = text.sub(/\A.*\n/, '') if told
    table = Crm::Knowledge::TableLines.new
    CSV.parse(text, col_sep: told || separator(text), liberal_parsing: true) do |row|
      table.add(row.each_with_index.to_h { |cell, index| [index, cell] })
    end
    table.lines.join("\n")
  rescue CSV::MalformedCSVError
    text
  end

  # The one that splits most lines in the same number of columns: a title above
  # the table may have commas of its own.
  def separator(text)
    lines = text.each_line.lazy.reject { |line| line.strip.empty? }.first(SAMPLE)
    SEPARATORS.max_by do |separator|
      counts = lines.map { |line| line.count(separator) }.reject(&:zero?).tally
      counts.map { |count, times| [times, count] }.max || [0, 0]
    end
  end
end

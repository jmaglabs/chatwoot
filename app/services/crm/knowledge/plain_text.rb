# Text of .txt, .md and .csv files. Runs in the child process only (see
# FileReader). Files saved by old Windows programs (Excel "CSV") are not UTF-8.
class Crm::Knowledge::PlainText
  BOMS = { "\xFF\xFE".b => 'UTF-16LE', "\xFE\xFF".b => 'UTF-16BE' }.freeze
  SEPARATORS = [';', ',', "\t", '|'].freeze
  MAX_CONTROL_SHARE = 0.02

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
    table = Crm::Knowledge::TableLines.new
    CSV.parse(text.gsub(/\r\n?/, "\n"), col_sep: separator(text), liberal_parsing: true) do |row|
      table.add(row.each_with_index.to_h { |cell, index| [index, cell] })
    end
    table.lines.join("\n")
  rescue CSV::MalformedCSVError
    text
  end

  def separator(text)
    line = text.each_line.find { |item| !item.strip.empty? }.to_s
    SEPARATORS.max_by { |separator| line.count(separator) }
  end
end

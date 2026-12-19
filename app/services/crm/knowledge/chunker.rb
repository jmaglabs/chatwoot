# Splits the text of a file into pieces the AI can receive one by one:
#
#   Crm::Knowledge::Chunker.new(text, table: false).chunks
#   # => [{ heading: nil, content: "..." }, ...]
#
# Nothing is dropped: the contents joined give the text back. Text breaks at the
# end of a paragraph when there is one near, and a short title goes with what
# follows it. In a spreadsheet each piece keeps, in `heading`, the sheet name
# and the row with the column titles.
class Crm::Knowledge::Chunker
  SIZE = 1_000
  TITLE = 80
  HEADING = 300

  def initialize(text, table: false)
    @text = text
    @table = table
  end

  def chunks
    return pack(@text).map { |content| { heading: nil, content: content } } unless @table

    @text.split(/(?<=\n\n)/).flat_map do |block|
      heading = table_heading(block)
      pack(block).each_with_index.map { |content, index| { heading: index.zero? ? nil : heading, content: content } }
    end
  end

  private

  def pack(text)
    pieces = []
    lines = []
    size = 0
    lines_of(text).each do |line|
      if size + line.length > SIZE
        lines = close(pieces, lines)
        size = lines.sum(&:length)
      end
      lines << line
      size += line.length
    end
    pieces << lines.join if lines.any?
    pieces
  end

  # A line longer than a piece breaks between words.
  def lines_of(text)
    text.lines.flat_map do |line|
      line.length > SIZE / 2 ? line.scan(/.{1,#{(SIZE / 2) - 1}}(?:\s|\z)|.{1,#{SIZE / 2}}/mo) : [line]
    end
  end

  # Saves a piece and returns the lines left for the next one.
  def close(pieces, lines)
    cut = @table ? lines.size : break_point(lines)
    pieces << lines.first(cut).join
    lines.drop(cut)
  end

  def break_point(lines)
    blank = lines.each_index.reverse_each.find { |index| lines[index].strip.empty? && big_enough?(lines, index + 1) }
    cut = blank ? blank + 1 : lines.size
    cut -= 1 while cut > 1 && title?(lines[cut - 1]) && big_enough?(lines, cut - 1)
    cut
  end

  def big_enough?(lines, count)
    lines.first(count).sum(&:length) >= SIZE / 2
  end

  def title?(line)
    text = line.strip
    text.empty? || (text.length <= TITLE && !text.match?(/[.;,!?]\z/))
  end

  def table_heading(block)
    lines = block.lines.map(&:chomp)
    titles = lines.index { |line| line.include?(' | ') } || 0
    lines.first(titles + 1).last(3).join("\n").truncate(HEADING)
  end
end

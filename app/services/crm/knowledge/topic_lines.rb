# The text of a file as numbered lines, so the AI says where each topic starts
# and ends and never writes the content itself: what becomes an article is the
# text of the file, not a version of it.
#
#   lines = Crm::Knowledge::TopicLines.new(text, table: false)
#   lines.window_end(0)     # => 180 (the next window starts there)
#   lines.numbered(0, 180)  # => "1| ...\n2| ..."
#   lines.content(3, 9)     # => text of those lines
class Crm::Knowledge::TopicLines
  # A longer line breaks between words.
  LINE = 600
  # Characters sent in one call.
  WINDOW = 14_000
  # Only underscores, dashes and the like: the rule drawn between parts of a page, not content.
  RULE = /\A[ \t]*[_\u2013-\u2015\u2500-\u257F=*~·•-](?:[ \t]*[_\u2013-\u2015\u2500-\u257F=*~·•-]){2,}\s*\z/

  def initialize(text, table: false)
    @table = table
    @lines = []
    # In a spreadsheet, the sheet name and the column titles of each line.
    @headings = []
    add(text)
  end

  def size
    @lines.size
  end

  def empty?
    @lines.empty?
  end

  def window_end(from)
    used = 0
    (from...size).each do |index|
      used += @lines[index].length
      return index if used > WINDOW && index > from
    end
    size
  end

  def numbered(from, to)
    (from...to).map { |index| "#{index + 1}| #{@lines[index].chomp}" }.join("\n")
  end

  def chars(from, to)
    (from...to).sum { |index| @lines[index].length }
  end

  # The lines of a topic, in pieces of at most `limit` characters. A piece of a
  # spreadsheet that starts after the column titles gets them again.
  def pieces(from, to, limit)
    groups = (from...to).each_with_object([]) do |index, list|
      if list.empty? || length(list.last) + @lines[index].length > limit
        list << [index]
      else
        list.last << index
      end
    end
    groups.filter_map { |group| piece(group) }
  end

  private

  def length(indexes)
    @headings[indexes.first].to_s.length + 1 + indexes.sum { |index| @lines[index].length }
  end

  def piece(indexes)
    body = indexes.map { |index| @lines[index] }.grep_v(RULE).join.strip
    return if body.empty?

    [@headings[indexes.first], body].compact_blank.join("\n")
  end

  def add(text)
    return text.lines.each { |line| push(line, nil) } unless @table

    text.split(/(?<=\n\n)/).each { |block| add_sheet(block.lines) }
  end

  def add_sheet(rows)
    titles = rows.index { |row| row.include?(' | ') } || 0
    heading = rows.first(titles + 1).last(3).map(&:chomp).join("\n").truncate(Crm::Knowledge::Chunker::HEADING)
    rows.each_with_index { |row, index| push(row, (heading if index > titles)) }
  end

  def push(line, heading)
    parts = line.length > LINE ? line.scan(/.{1,#{LINE - 1}}(?:\s|\z)|.{1,#{LINE}}/mo) : [line]
    parts.each do |part|
      @lines << part
      @headings << heading
    end
  end
end

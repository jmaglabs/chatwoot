# Rows of a spreadsheet as lines, cells split by " | " and empty cells kept, so
# the columns stay lined up with the titles of the first row. Runs in the child
# process only (see FileReader).
class Crm::Knowledge::TableLines
  # A wider gap is layout, not a column without value.
  MAX_GAP = 50

  attr_reader :lines

  def initialize
    @lines = []
    @length = 0
  end

  # cells: { column index => text }
  def add(cells)
    # Counted before touching the texts: a small file may repeat one long text
    # in thousands of cells.
    Crm::Knowledge::FileReader.check_length(@length + cells.sum { |_, text| text.to_s.length })
    cells = cells.transform_values { |text| text.to_s.gsub(/[[:space:]]+/, ' ').strip }.reject { |_, text| text.empty? }
    return if cells.empty?

    @lines << line(cells)
    @length += @lines.last.length
    Crm::Knowledge::FileReader.check_length(@length)
  end

  private

  def line(cells)
    last = -1
    cells.sort.flat_map do |column, text|
      gap = [column - last - 1, MAX_GAP].min
      last = column
      Array.new(gap, '') << text
    end.join(' | ')
  end
end

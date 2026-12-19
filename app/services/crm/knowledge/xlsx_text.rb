# Text of an Excel workbook: each visible sheet with its name and one line per
# row. Formulas give the value Excel saved; nothing is calculated. Sheets and
# columns someone hid (costs, notes) stay out, so the AI never tells them to a
# customer; filtered rows stay in. Runs in the child process only (see
# FileReader).
class Crm::Knowledge::XlsxText
  DATE_FORMATS = [*14..22, 45, 47].freeze
  DURATION_FORMAT = 46
  PERCENT_FORMATS = [9, 10].freeze

  def initialize(path)
    @path = path
  end

  def read
    Crm::Knowledge::OfficePackage.new(@path).open do |package|
      @package = package
      load_workbook
      length = 0
      texts = @workbook.sheets.filter_map do |sheet|
        sheet_text(sheet)&.tap { |text| Crm::Knowledge::FileReader.check_length(length += text.length) }
      end
      { text: texts.join("\n\n") }
    end
  end

  private

  def load_workbook
    path = @package.main_part('xl')
    folder = "#{File.dirname(path)}/"
    @workbook = @package.parse(path, handler(Workbook))
    @parts = @package.relations("#{folder}_rels/#{File.basename(path)}.rels", folder)
    @strings = @package.parse(part_path('/sharedStrings'), handler(SharedStrings)).strings
    @formats = @package.parse(part_path('/styles'), handler(Styles)).kinds
  end

  def part_path(type)
    @parts.values.find { |part| part[:type].end_with?(type) }&.fetch(:path).to_s
  end

  def sheet_text(sheet)
    path = @parts.dig(sheet[:id], :path)
    return if path.nil? || sheet[:hidden]

    rows = handler(Sheet)
    rows.setup(strings: @strings, formats: @formats, date1904: @workbook.date1904)
    lines = @package.parse(path, rows).table.lines
    ["Aba: #{sheet[:name]}", *lines].join("\n") if lines.any?
  end

  def handler(collector)
    Class.new(Crm::Knowledge::OfficePackage.handler_class) { include collector }.new
  end

  module Workbook
    attr_reader :date1904

    def sheets
      @sheets ||= []
    end

    def open_tag(name, attrs)
      @date1904 = %w[1 true].include?(attrs['date1904']) if name == 'workbookPr'
      return unless name == 'sheet'

      sheets << { name: attrs['name'].to_s.gsub(/[[:space:]]+/, ' '), id: attrs['id'], hidden: attrs['state'].to_s.match?(/hidden/i) }
    end
  end

  # `rPh` is the reading aid of Asian text, not part of it.
  module SharedStrings
    def strings
      @strings ||= []
    end

    def open_tag(name, _attrs)
      strings << +'' if name == 'si'
      @phonetic = true if name == 'rPh'
      @in_text = true if name == 't'
    end

    def close_tag(name)
      @phonetic = false if name == 'rPh'
      @in_text = false if name == 't'
    end

    def characters(string)
      strings.last << string if @in_text && !@phonetic && strings.any?
    end
  end

  # What each cell style means for a number: :date, :duration, :percent or nil.
  module Styles
    def kinds
      @kinds ||= []
    end

    def open_tag(name, attrs)
      custom[attrs['numFmtId'].to_i] = attrs['formatCode'].to_s if name == 'numFmt'
      @in_cells = true if name == 'cellXfs'
      kinds << kind(attrs['numFmtId'].to_i) if name == 'xf' && @in_cells
    end

    def close_tag(name)
      @in_cells = false if name == 'cellXfs'
    end

    private

    def custom
      @custom ||= {}
    end

    def kind(id)
      return :percent if PERCENT_FORMATS.include?(id)
      return :date if DATE_FORMATS.include?(id)
      return :duration if id == DURATION_FORMAT || custom[id].to_s.match?(/\[h+\]/i)

      code = custom[id].to_s.gsub(/"[^"]*"|\\.|\[[^\]]*\]/, '')
      return :percent if code.include?('%')

      :date if code.match?(/[dyh]/i)
    end
  end

  module Sheet
    attr_reader :table

    def setup(strings:, formats:, date1904:)
      @strings = strings
      @formats = formats
      @epoch = date1904 ? Time.utc(1904, 1, 1) : Time.utc(1899, 12, 30)
      @table = Crm::Knowledge::TableLines.new
      @hidden = []
    end

    def open_tag(name, attrs)
      case name
      when 'col' then @hidden << (attrs['min'].to_i..attrs['max'].to_i) if %w[1 true].include?(attrs['hidden'])
      when 'row' then start_row
      when 'c' then start_cell(attrs)
      when 'v', 't' then @in_value = true
      when 'rPh' then @phonetic = true
      end
    end

    def close_tag(name)
      case name
      when 'v', 't' then @in_value = false
      when 'rPh' then @phonetic = false
      when 'c' then close_cell
      when 'row' then @table.add(@cells || {})
      end
    end

    def characters(string)
      @value << string if @in_value && !@phonetic && @value
    end

    private

    def start_row
      @cells = {}
      @column = -1
    end

    def start_cell(attrs)
      letters = attrs['r'].to_s[/\A[A-Z]{1,3}/]
      @column = letters ? letters.each_byte.reduce(0) { |sum, byte| (sum * 26) + byte - 64 } - 1 : @column.to_i + 1
      @type = attrs['t']
      @format = @formats[attrs['s'].to_i]
      @value = +''
    end

    def close_cell
      return if @cells.nil? || @value.to_s.empty? || @hidden.any? { |range| range.cover?(@column + 1) }

      @cells[@column] = cell_text
    end

    def cell_text
      case @type
      when 's' then @strings[@value.to_i].to_s
      when 'b' then @value == '1' ? 'Sim' : 'Não'
      when 'e' then ''
      when 'str', 'inlineStr', 'd' then @value
      else number_text
      end
    end

    def number_text
      number = Float(@value, exception: false)
      return @value if number.nil? || !number.finite?

      case @format
      when :percent then "#{plain(number * 100)}%"
      when :duration then duration_text(number)
      when :date then (0...2_958_466).cover?(number) ? date_text(number) : plain(number)
      else plain(number, @value)
      end
    end

    # 0.1 + 0.2 is saved as 0.30000000000000004. Codes keep all their digits.
    def plain(number, text = nil)
      return text if text&.match?(/\A-?\d+\z/)
      return format('%.0f', number) if number == number.to_i

      short = format('%.12g', number)
      return short unless short.include?('e')

      format("%.#{11 - Math.log10(number.abs).floor}f", number).sub(/0+\z/, '')
    end

    # Hours past 24 go on: 30:00.
    def duration_text(number)
      minutes = (number.abs * 1440).round
      format('%<sign>s%<hours>d:%<minutes>02d', sign: ('-' if number.negative?), hours: minutes / 60, minutes: minutes % 60)
    end

    def date_text(number)
      time = (@epoch + (number * 86_400).round)
      return time.strftime('%H:%M') if number < 1
      return time.strftime('%d/%m/%Y') if (number % 1).zero?

      time.strftime('%d/%m/%Y %H:%M')
    end
  end
end

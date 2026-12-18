# The zip of a .docx or .xlsx. Runs in the child process only (see FileReader).
#
# Reads only the XML parts the caller asks for, with a limit on what they unpack
# to (counted while unpacking, the sizes declared in the zip are not trusted).
# Macros, embedded files and links are never opened. An XML part with a DTD is
# refused: Office never writes one, and that is where external and recursive
# entities live.
class Crm::Knowledge::OfficePackage
  MAX_ENTRIES = 5_000
  MAX_UNPACKED = 50 * 1024 * 1024
  OLE_SIGNATURE = "\xD0\xCF\x11\xE0".b
  ENCRYPTED_MARK = 'EncryptedPackage'.encode('UTF-16LE').b
  STEP = 64 * 1024

  # Collects the elements of one XML part; subclasses override `open_tag`,
  # `close_tag` and `characters`.
  def self.handler_class
    @handler_class ||= begin
      require 'nokogiri'
      Class.new(Nokogiri::XML::SAX::Document) do
        # rubocop:disable Metrics/ParameterLists -- signature of Nokogiri
        def start_element_namespace(name, attrs = [], _prefix = nil, _uri = nil, _namespaces = [])
          open_tag(name, attrs.to_h { |attr| [attr.localname, attr.value] })
        end
        # rubocop:enable Metrics/ParameterLists

        def end_element_namespace(name, _prefix = nil, _uri = nil)
          close_tag(name)
        end

        def open_tag(_name, _attrs); end

        def close_tag(_name); end
      end
    end
  end

  def initialize(path)
    require 'zip'
    @path = path
    @left = MAX_UNPACKED
  end

  def open
    refuse_ole
    Zip::File.open(@path) do |zip|
      raise unreadable('too_heavy') if zip.size > MAX_ENTRIES

      @zip = zip
      yield self
    end
  rescue Zip::Error
    raise unreadable('damaged')
  end

  # Path of the main part (word/document.xml, xl/workbook.xml).
  def main_part(folder)
    target = relations('_rels/.rels', '').values.find { |part| part[:type].end_with?('/officeDocument') }&.dig(:path)
    raise unreadable('wrong_type') unless target&.start_with?("#{folder}/") && part?(target)

    target
  end

  # { 'rId1' => { type:, path: } } of a relationships part.
  def relations(path, folder)
    found = {}
    parse(path, Class.new(self.class.handler_class) do
      define_method(:open_tag) do |name, attrs|
        next unless name == 'Relationship' && attrs['TargetMode'] != 'External'

        target = attrs['Target'].to_s
        path = target.start_with?('/') ? target.delete_prefix('/') : "#{folder}#{target}"
        found[attrs['Id']] = { type: attrs['Type'].to_s, path: path }
      end
    end.new)
    found
  end

  def part?(path)
    !@zip.find_entry(path).nil?
  end

  def parse(path, handler)
    return handler unless part?(path)

    xml = unpack(@zip.find_entry(path))
    raise unreadable('damaged') if !xml.valid_encoding? || xml.match?(/<!(DOCTYPE|ENTITY)/i)

    Nokogiri::XML::SAX::Parser.new(handler, 'UTF-8').parse_memory(xml, 'UTF-8')
    handler
  end

  private

  def unpack(entry)
    raise unreadable('password') if entry.encrypted?

    data = +''.b
    entry.get_input_stream do |stream|
      while (part = stream.read(STEP))
        @left -= part.bytesize
        raise unreadable('too_heavy') if @left.negative?

        data << part
      end
    end
    data.force_encoding('UTF-8').delete_prefix("\uFEFF")
  end

  # Office wraps a file with password in an old OLE container, which is also
  # what .doc and .xls are.
  def refuse_ole
    head = File.binread(@path, 4)
    return unless head == OLE_SIGNATURE

    raise unreadable(File.binread(@path).include?(ENCRYPTED_MARK) ? 'password' : 'wrong_type')
  end

  def unreadable(code)
    Crm::Knowledge::FileReader::Unreadable.new(code)
  end
end

# Reads an export in a JSON file (format in docs/inbox-history-import.md). Used for tests with
# fictitious data; real customer data comes from the read-only API (Sources::UucabApi), straight to
# the Chatwoot server, so no file with customer data is kept anywhere.
class InboxHistoryImport::Sources::JsonFile
  def initialize(path)
    @path = Pathname.new(path).expand_path
    @data = JSON.parse(File.read(@path))
    @conversations = Array(@data['conversas'])
  end

  def phone_number
    @data['numero']
  end

  def totals
    @data['totais'] || {}
  end

  def each_conversation(&)
    @conversations.each { |conversation| yield conversation.except('mensagens') }
  end

  def messages(conversation_id)
    conversation = @conversations.find { |item| item['id'].to_s == conversation_id.to_s }
    Array(conversation&.dig('mensagens'))
  end

  # A fixture file next to the JSON ("arquivo": "midia/foto.jpg") or a link fetched with SafeFetch.
  def open_attachment(attachment)
    local = local_file(attachment)
    return File.open(local, 'rb') { |io| yield io, attachment[:content_type], attachment[:filename] || local.basename.to_s } if local

    raise ArgumentError, 'anexo sem arquivo nem link' if attachment[:url].blank?

    SafeFetch.fetch(attachment[:url], validate_content_type: false) do |result|
      yield result.tempfile, result.content_type, attachment[:filename] || result.filename
    end
  end

  private

  def local_file(attachment)
    raw = @conversations.lazy.flat_map { |c| Array(c['mensagens']) }.flat_map { |m| Array(m['anexos']) }
                        .find { |a| a['id'].to_s == attachment[:external_id] }
    name = raw&.dig('arquivo')
    return if name.blank?

    file = @path.dirname.join(name).expand_path
    raise ArgumentError, 'anexo fora da pasta da exportação' unless file.to_s.start_with?("#{@path.dirname}/")

    file
  end
end

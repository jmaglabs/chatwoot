# The unread conversations of the source sent as a file: one JSON line per number,
#   { numero, itens: [ { conversa_id, nao_lidas, primeira_nao_lida_id, primeira_nao_lida_em, situacao } ],
#     total_conversas, proximo_cursor, contado_em }
# Same items as GET /nao_lidas, for InboxHistoryImport::UnreadSync. Ids and counts only; the file stays on the
# Chatwoot server. A number missing from the file stops the sync, so a wrong file never reads as "nothing unread".
# So does a cut line (proximo_cursor set, or total_conversas missing or other than the items), before any change.
class InboxHistoryImport::Sources::UnreadFile
  # The file cannot be trusted for this number: the sync stops before any change.
  class Invalid < ArgumentError; end

  attr_reader :counted_at

  def initialize(path, phone_number)
    @path = path
    @phone_number = phone_number
  end

  def each_unread(&)
    line = lines.find { |entry| digits(entry['numero']) == digits(@phone_number) }
    raise Invalid, 'número da caixa fora do arquivo de não lidas' if line.nil? || digits(@phone_number).empty?

    check_whole(line)
    @counted_at = line['contado_em']
    Array(line['itens']).each(&)
  end

  private

  def check_whole(line)
    raise Invalid, 'linha do número cortada no arquivo de não lidas: proximo_cursor preenchido' if line['proximo_cursor'].present?

    total = line['total_conversas']
    size = Array(line['itens']).size
    return if total.is_a?(Integer) && total == size

    raise Invalid, "linha do número cortada no arquivo de não lidas: total_conversas #{total.inspect}, itens #{size}"
  end

  def lines
    File.readlines(@path, chomp: true).compact_blank.map { |text| JSON.parse(text) }
  end

  def digits(value)
    value.to_s.gsub(/\D/, '')
  end
end

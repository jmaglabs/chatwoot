# The unread conversations of the source sent as a file: one JSON line per number,
#   { numero, itens: [ { conversa_id, nao_lidas, primeira_nao_lida_id, primeira_nao_lida_em, situacao } ],
#     total_conversas, proximo_cursor, contado_em }
# Same items as GET /nao_lidas, for InboxHistoryImport::UnreadSync. Ids and counts only; the file stays on the
# Chatwoot server. A number missing from the file stops the sync, so a wrong file never reads as "nothing unread".
class InboxHistoryImport::Sources::UnreadFile
  attr_reader :counted_at

  def initialize(path, phone_number)
    @path = path
    @phone_number = phone_number
  end

  def each_unread(&)
    line = lines.find { |entry| digits(entry['numero']) == digits(@phone_number) }
    raise ArgumentError, 'número da caixa fora do arquivo de não lidas' if line.nil? || digits(@phone_number).empty?

    @counted_at = line['contado_em']
    Array(line['itens']).each(&)
  end

  private

  def lines
    File.readlines(@path, chomp: true).compact_blank.map { |text| JSON.parse(text) }
  end

  def digits(value)
    value.to_s.gsub(/\D/, '')
  end
end

# De quem é um e-mail recebido e quais endereços podem sair no arquivo.
#
# A caixa grava todo e-mail recebido com o contato da conversa como remetente,
# também quando quem respondeu foi outra pessoa em cópia (MailboxSanitizer). Por
# isso, aqui vale o endereço de quem enviou, nunca o `sender` da mensagem.
class DataExports::Person::EmailIdentity
  ADDRESS = /[^\s<>,;:"'()\[\]]+@[^\s<>,;:"'()\[\]]+/

  def initialize(contact)
    @contact = contact
  end

  # true ou false; nil quando o e-mail não diz quem enviou.
  def wrote?(email)
    return unless email.is_a?(Hash)

    senders = parse([email['from'], email.dig('headers', 'x-original-sender')])
    senders.intersect?(addresses) if senders.any?
  end

  # O contato pode ter trocado de e-mail: o endereço antigo continua no canal.
  def addresses
    @addresses ||= parse([@contact.email, *email_channels.pluck(:source_id)])
  end

  # Mantém os endereços da pessoa e da caixa. Os de outras pessoas ficam ocultos.
  def visible(value, inbox)
    allowed = addresses + inbox_addresses(inbox)
    Array.wrap(value).compact_blank.map do |item|
      found = parse(item)
      found.any? && (found - allowed).empty? ? item : I18n.t('person_exports.values.hidden_address')
    end
  end

  # Mensagens que podem ser da pessoa: gravadas em nome dela ou com o endereço dela no e-mail.
  def candidates(messages)
    own = messages.where(sender_type: 'Contact', sender_id: @contact.id)
    return own if addresses.empty?

    patterns = addresses.map { |address| "%#{ActiveRecord::Base.sanitize_sql_like(address.to_json[1..-2])}%" }
    own.or(messages.incoming.where(content_type: :incoming_email)
                   .where("messages.content_attributes #>> '{}' ILIKE ANY (ARRAY[?])", patterns))
  end

  private

  def email_channels
    @contact.contact_inboxes.joins(:inbox).where(inboxes: { channel_type: 'Channel::Email' })
  end

  def inbox_addresses(inbox)
    @inbox_addresses ||= {}
    @inbox_addresses[inbox&.id] ||= inbox&.email? ? parse([inbox.channel.email, inbox.channel.forward_to_email]) : []
  end

  def parse(values)
    Array.wrap(values).flatten.flat_map { |value| value.to_s.downcase.scan(ADDRESS) }.uniq
  end
end

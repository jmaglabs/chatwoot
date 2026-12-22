# Marks a contact as "do not send automated messages" when the customer sends
# one of the account exit keywords (CrmSendSetting#opt_out_keywords) as the
# whole message. It only records the opt-out: nothing is sent back.
class CrmSendStopListener < BaseListener
  def message_created(event)
    message = event.data[:message]
    return unless customer_message?(message)

    # A lead of the first contact of the Equipe de IA who does not want it goes to the Lista de bloqueio.
    Crm::AiTeam::Qualifier::OptOut.check(message)

    keyword = CrmSendSetting.opt_out_keyword(message.account_id, message.content)
    return if keyword.nil?

    contact = message.sender.is_a?(Contact) ? message.sender : message.conversation&.contact
    return if contact.nil? || contact.account_id != message.account_id

    CrmContactOptOut.mark!(contact, reason: 'keyword', keyword: keyword, source_message: message)
  end

  private

  def customer_message?(message)
    message.present? && message.incoming? && !message.private? && message.content.present?
  end
end

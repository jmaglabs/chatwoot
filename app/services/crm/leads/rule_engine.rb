# Marks contacts as leads when something that just happened matches an active
# rule. Called by CrmLeadListener, so it only sees new events; old contacts are
# marked by Crm::Leads::ExistingContacts, when an administrator asks for it.
# The oldest matching rule wins. Contacts that already have a mark, even one
# removed by hand, are left alone.
class Crm::Leads::RuleEngine
  def initialize(contact)
    @contact = contact
  end

  def message_received(message)
    ad_headline = message.ad_referral&.dig('headline')
    apply_first(%w[whatsapp_ad inbox first_message], message.conversation, ad_headline: ad_headline) do |rule|
      case rule.condition_type
      when 'whatsapp_ad' then message.content_attributes[:referral].present?
      when 'inbox' then rule.inbox_id == message.inbox_id && first_message?(message, inbox_id: message.inbox_id)
      when 'first_message' then rule.keyword_in?(message.content) && first_message?(message)
      end
    end
  end

  def labels_added(titles, conversation: nil)
    apply_first(%w[label], conversation) { |rule| rule.label.present? && titles.include?(rule.label.title) }
  end

  def lead_received(lead_source, conversation: nil)
    apply_first(%w[lead_source], conversation) { |rule| rule.lead_source_id == lead_source.id }
  end

  private

  def apply_first(condition_types, conversation, ad_headline: nil, &)
    rules = CrmLeadRule.active.where(account_id: @contact.account_id, condition_type: condition_types).order(:id).to_a
    return if rules.empty? || CrmLeadMark.exists?(contact_id: @contact.id)

    rule = rules.find(&)
    headline = ad_headline if rule&.condition_type == 'whatsapp_ad'
    return if rule.nil? || CrmLeadMark.mark_by_rule!(@contact, rule, ad_headline: headline).nil?

    Crm::Funnels::AutomationService.new.contact_marked_as_lead(rule, @contact, conversation)
  end

  # No earlier message of the contact (in the inbox, when given).
  def first_message?(message, filters = {})
    Message.incoming.where(sender: @contact, account_id: message.account_id, **filters).where(id: ...message.id).none?
  end
end

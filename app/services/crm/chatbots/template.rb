# Fills the variables of a chatbot text: the ones of the follow-ups and the
# fields a chatbot knows ({{contact.email}}, {{contact.custom.cidade}}).
class Crm::Chatbots::Template < Crm::Followups::Template
  VARIABLES = (Crm::Followups::StepsValidator::VARIABLES + Crm::Chatbots::Fields::CONTACT).uniq.freeze

  private

  def values
    @values || super.tap { |values| values.default_proc = ->(_hash, name) { field(name) } }
  end

  def field(name)
    return unless Crm::Chatbots::Fields::CONTACT.include?(name) || Crm::Chatbots::Fields.custom?(name)

    value = Crm::Chatbots::Fields.new(@conversation).value(name)
    value.to_s.match?(/\A\d{4}-\d{2}-\d{2}\z/) ? Date.iso8601(value).strftime('%d/%m/%Y') : value
  rescue Date::Error
    value
  end
end

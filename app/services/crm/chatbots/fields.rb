# Fields a chatbot reads and fills: contact.name, contact.email,
# contact.phone_number and the account's custom attributes
# (contact.custom.KEY, conversation.custom.KEY).
class Crm::Chatbots::Fields
  CONTACT = %w[contact.name contact.email contact.phone_number].freeze
  CUSTOM = /\A(contact|conversation)\.custom\.(.+)\z/
  MODELS = { 'contact' => 'contact_attribute', 'conversation' => 'conversation_attribute' }.freeze
  # What each type of attribute can keep, by the type of the question.
  ANSWERS = {
    'text' => Crm::Chatbots::Answer::TYPES, 'link' => %w[text],
    'number' => %w[number], 'currency' => %w[number], 'percent' => %w[number], 'date' => %w[date],
    'list' => %w[text], 'checkbox' => []
  }.freeze
  CONTACT_ANSWERS = {
    'contact.name' => %w[text], 'contact.email' => %w[email], 'contact.phone_number' => %w[phone]
  }.freeze

  class << self
    def custom?(field)
      field.to_s.match?(CUSTOM)
    end

    # { "contact.custom.cidade" => "text", ... }: the custom fields of the account and their types.
    def custom_types(account_id)
      definitions = CustomAttributeDefinition.where(account_id: account_id, attribute_model: MODELS.values)
      definitions.pluck(:attribute_model, :attribute_key, :attribute_display_type).to_h do |model, key, type|
        ["#{MODELS.key(model)}.custom.#{key}", type]
      end
    end
  end

  def initialize(conversation)
    @conversation = conversation
    @contact = conversation.contact
  end

  def value(field)
    return @contact&.real_name if field == 'contact.name'
    return @contact&.public_send(field.delete_prefix('contact.')) if CONTACT.include?(field)

    owner, key = custom(field)
    (owner&.custom_attributes || {})[key]
  end

  # Saves one value. A value the record refuses (an email another contact has)
  # is left out and the flow goes on. Returns whether it was saved.
  def save(field, value)
    if CONTACT.include?(field)
      store_contact(field.delete_prefix('contact.'), value)
    else
      owner, key = custom(field)
      return false if owner.nil?

      store(owner, custom_attributes: (owner.custom_attributes || {}).merge(key => typed(field, value)))
    end
  end

  private

  def custom(field)
    model, key = field.to_s.match(CUSTOM)&.captures
    [{ 'contact' => @contact, 'conversation' => @conversation }[model], key]
  end

  # Nobody proved the email or phone the customer typed (Crm::Ai::PersonProof).
  def store_contact(attribute, value)
    return false if @contact.nil?

    @contact.assign_attributes(attribute => value)
    Crm::Ai::PersonProof.typed_changes(@contact)
    store(@contact, {})
  end

  def store(owner, attributes)
    return false if owner.nil?
    return true if owner.update(attributes)

    owner.restore_attributes
    false
  end

  # A list keeps one of its own values, whatever the case or the accents typed.
  def typed(field, value)
    model, key = field.match(CUSTOM).captures
    definition = CustomAttributeDefinition.find_by(account_id: @conversation.account_id, attribute_model: MODELS[model], attribute_key: key)
    return value unless definition&.list?

    wanted = Crm::Followups::KeywordClassifier.normalize(value)
    Array(definition.attribute_values).find { |item| Crm::Followups::KeywordClassifier.normalize(item) == wanted } || value
  end
end

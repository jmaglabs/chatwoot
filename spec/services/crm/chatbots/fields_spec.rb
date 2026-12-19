require 'rails_helper'

# Fields, conditions and variables read the same values.
RSpec.describe Crm::Chatbots::Fields do
  let(:account) { create(:account) }
  let(:contact) { create(:contact, account: account, name: 'Ana Souza', email: 'ana@exemplo.com', custom_attributes: { 'cidade' => 'São Paulo' }) }
  let(:conversation) { create(:conversation, account: account, contact: contact) }
  let(:fields) { described_class.new(conversation) }

  def attribute(key, type: :text, model: :contact_attribute, **details)
    create(:custom_attribute_definition, account: account, attribute_key: key, attribute_display_type: type, attribute_model: model, **details)
  end

  def met?(operator, field, value = nil)
    Crm::Chatbots::Rules.new(conversation).met?('type' => 'field', 'operator' => operator, 'field' => field, 'value' => value)
  end

  it 'saves contact and custom fields' do
    attribute('pedido', type: :number, model: :conversation_attribute)

    expect(fields.save('contact.name', 'Ana Lima')).to be(true)
    expect(fields.save('contact.custom.bairro', 'Centro')).to be(true)
    expect(fields.save('conversation.custom.pedido', 42)).to be(true)

    expect(contact.reload).to have_attributes(name: 'Ana Lima', custom_attributes: { 'cidade' => 'São Paulo', 'bairro' => 'Centro' })
    expect(conversation.reload.custom_attributes).to eq('pedido' => 42)
  end

  it 'leaves out an email another contact already has' do
    create(:contact, account: account, email: 'bia@exemplo.com')

    expect(fields.save('contact.email', 'bia@exemplo.com')).to be(false)
    expect(fields.value('contact.email')).to eq('ana@exemplo.com')
    expect(fields.save('contact.name', 'Ana Lima')).to be(true)
  end

  it 'keeps the value of the list, whatever the way it was typed' do
    attribute('plano', type: :list, attribute_values: %w[Básico Avançado])
    fields.save('contact.custom.plano', 'basico')
    expect(contact.reload.custom_attributes['plano']).to eq('Básico')
  end

  it 'compares texts without case or accents, numbers and dates', :aggregate_failures do
    contact.update!(custom_attributes: { 'cidade' => 'São Paulo', 'idade' => 30, 'visita' => '2026-12-20' })

    expect(met?('equals', 'contact.custom.cidade', 'sao paulo')).to be(true)
    expect(met?('not_equals', 'contact.custom.cidade', 'sao paulo')).to be(false)
    expect(met?('contains', 'contact.custom.cidade', 'Paulo')).to be(true)
    expect(met?('filled', 'contact.custom.cidade')).to be(true)
    expect(met?('empty', 'contact.custom.bairro')).to be(true)
    expect(met?('greater', 'contact.custom.idade', '29,5')).to be(true)
    expect(met?('less', 'contact.custom.idade', 30)).to be(false)
    expect(met?('greater', 'contact.custom.visita', '2026-12-19')).to be(true)
    expect(met?('greater', 'contact.custom.cidade', 10)).to be(false)
    expect(met?('less', 'contact.custom.bairro', 10)).to be(false)
  end

  it 'checks labels and business hours' do
    rules = Crm::Chatbots::Rules.new(conversation)
    conversation.update!(label_list: ['vip'])
    expect(rules.met?('type' => 'label', 'operator' => 'has', 'label' => 'vip')).to be(true)
    expect(rules.met?('type' => 'label', 'operator' => 'has_not', 'label' => 'vip')).to be(false)
    expect(rules.met?('type' => 'business_hours', 'operator' => 'open')).to be(true)

    conversation.inbox.update!(working_hours_enabled: true)
    conversation.inbox.working_hours.update_all(closed_all_day: true, open_all_day: false) # rubocop:disable Rails/SkipsModelValidations
    expect(Crm::Chatbots::Rules.new(conversation.reload).met?('type' => 'business_hours', 'operator' => 'closed')).to be(true)
  end

  it 'fills the variables of a text' do
    contact.update!(custom_attributes: { 'cidade' => 'São Paulo', 'visita' => '2026-12-20' })
    text = 'Oi {{contact.first_name}} ({{contact.email}}), de {{contact.custom.cidade}}, até {{contact.custom.visita}}!{{contact.custom.nada}}'

    expect(Crm::Chatbots::Template.render(text, conversation)).to eq('Oi Ana (ana@exemplo.com), de São Paulo, até 20/12/2026!')
  end
end

require 'rails_helper'

RSpec.describe Crm::Leads::ExistingContacts do
  let(:account) { create(:account) }
  let(:contact) { create(:contact, account: account) }
  let(:conversation) { create(:conversation, account: account, contact: contact) }

  def receive_message(content = 'Oi', **attributes)
    create(:message, { account: account, conversation: conversation, inbox: conversation.inbox, sender: contact,
                       message_type: :incoming, content: content }.merge(attributes))
  end

  def matched(**attributes)
    described_class.new(create(:crm_lead_rule, account: account, **attributes)).contacts
  end

  it 'finds who wrote from a WhatsApp ad' do
    whatsapp = create(:channel_whatsapp, account: account, sync_templates: false, validate_provider_config: false).inbox
    ad_contact = create(:contact, account: account)
    ad_conversation = create(:conversation, account: account, inbox: whatsapp, contact: ad_contact)
    receive_message('um texto com "referral":{ no meio', conversation: ad_conversation, inbox: whatsapp,
                                                         content_attributes: { note: '"referral":{' })
    receive_message('Oi', conversation: ad_conversation, inbox: whatsapp, sender: ad_contact,
                          content_attributes: { referral: { source_id: '1', source_type: 'ad' } })

    expect(matched).to eq([ad_contact])
  end

  it 'finds who wrote to the inbox' do
    receive_message
    create(:message, account: account)

    expect(matched(condition_type: 'inbox', inbox: conversation.inbox)).to eq([contact])
  end

  it 'finds who has the label, on the contact or on a conversation' do
    label = create(:label, account: account, title: 'vip')
    other = create(:contact, account: account)
    other.add_labels(['vip'])
    conversation.add_labels(['vip'])
    create(:contact, account: account)

    expect(matched(condition_type: 'label', label: label)).to contain_exactly(contact, other)
  end

  it 'finds who wrote in the Instagram direct from an ad' do
    instagram = create(:channel_instagram, account: account).inbox
    ad_contact = create(:contact, account: account)
    ad_conversation = create(:conversation, account: account, inbox: instagram, contact: ad_contact)
    receive_message('Oi', conversation: ad_conversation, inbox: instagram, sender: ad_contact,
                          content_attributes: { referral: { source_id: '1', source_type: 'ad', platform: 'instagram' } })

    expect(matched).to eq([ad_contact])
  end

  it 'finds who came from the lead source, without test leads' do
    source = create(:crm_lead_source, account: account)
    create(:crm_lead_source_event, lead_source: source, contact: contact)
    create(:crm_lead_source_event, lead_source: source, contact: create(:contact, account: account), status: :test)

    expect(matched(condition_type: 'lead_source', lead_source: source)).to eq([contact])
  end

  it 'finds who came from any lead source of the account' do
    first = create(:crm_lead_source, account: account)
    second = create(:crm_lead_source, account: account)
    other = create(:contact, account: account)
    create(:crm_lead_source_event, lead_source: first, contact: contact)
    create(:crm_lead_source_event, lead_source: second, contact: other)
    create(:crm_lead_source_event, contact: create(:contact))

    expect(matched(condition_type: 'lead_source', any_lead_source: true)).to contain_exactly(contact, other)
  end

  it 'finds who answered the WhatsApp Flow' do
    whatsapp = create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
    flow = create(:whatsapp_flow, inbox: whatsapp.inbox)
    whatsapp_conversation = create(:conversation, account: account, inbox: flow.inbox, contact: contact)
    receive_message('Respondeu', conversation: whatsapp_conversation, inbox: flow.inbox,
                                 content_attributes: { whatsapp_flow_response: { whatsapp_flow_id: flow.id } })
    other = create(:conversation, account: account, inbox: flow.inbox)
    receive_message('Outro Flow', conversation: other, inbox: flow.inbox, sender: other.contact,
                                  content_attributes: { whatsapp_flow_response: { whatsapp_flow_id: flow.id + 1 } })

    expect(matched(condition_type: 'whatsapp_flow', whatsapp_flow: flow)).to eq([contact])
  end

  it 'finds the text only in the first message' do
    receive_message('100% interessado')
    later = create(:conversation, account: account)
    receive_message('Oi', conversation: later, sender: later.contact)
    receive_message('100% interessado', conversation: later, sender: later.contact)

    expect(matched(condition_type: 'first_message', keyword: '100% INTER')).to eq([contact])
  end

  it 'finds nothing for a rule without its target' do
    label = create(:label, account: account)
    rule = create(:crm_lead_rule, account: account, condition_type: 'label', label: label)
    label.destroy!

    expect(described_class.new(rule.reload).count).to eq(0)
  end

  it 'marks them, leaving alone who already had a mark' do
    unmarked = create(:contact, account: account)
    create(:crm_lead_mark, account: account, contact: unmarked, active: false)
    receive_message
    receive_message('Oi', sender: unmarked)
    rule = create(:crm_lead_rule, account: account, condition_type: 'inbox', inbox: conversation.inbox, name: 'Entrada')

    expect(described_class.new(rule).count).to eq(1)
    Crm::Leads::MarkExistingContactsJob.perform_now(rule)

    expect(contact.reload.crm_lead_mark).to have_attributes(active: true, origin: 'rule', origin_label: 'Entrada')
    expect(unmarked.reload.crm_lead_mark.active).to be false
    expect(CrmTask.count).to eq(0)
  end
end

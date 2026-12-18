require 'rails_helper'

RSpec.describe Whatsapp::MarketingPreferencesService do
  let(:channel) do
    create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
  end
  let(:account) { channel.account }
  let(:inbox) { channel.inbox }
  let(:contact) { create(:contact, account: account, phone_number: '+5511987650001') }
  let(:contact_inbox) { create(:contact_inbox, contact: contact, inbox: inbox, source_id: '5511987650001') }
  let!(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact, contact_inbox: contact_inbox) }

  def perform(value, at: 1_790_000_000, **attrs)
    preference = { wa_id: '5511987650001', detail: 'User requested', category: 'marketing_messages', value: value, timestamp: at }.merge(attrs)
    described_class.new(channel: channel, value: { user_preferences: [preference] }.with_indifferent_access).perform
  end

  it 'saves the stop and shows it once in the conversation', :aggregate_failures do
    expect { 2.times { perform('stop') } }.to change(conversation.messages.activity, :count).by(1)

    expect(WhatsappMarketingPreference.opted_out?(contact)).to be(true)
    expect(conversation.messages.activity.last.content).to eq(I18n.t('whatsapp_marketing_preferences.stopped'))
    expect(CrmContactOptOut.opted_out?(contact)).to be(false)
  end

  it 'undoes only what came from Meta', :aggregate_failures do
    CrmContactOptOut.mark!(contact, reason: 'manual')
    perform('stop')
    perform('resume', at: 1_790_000_060)

    expect(WhatsappMarketingPreference.opted_out?(contact)).to be(false)
    expect(CrmContactOptOut.opted_out?(contact)).to be(true)
    expect(conversation.messages.activity.last.content).to eq(I18n.t('whatsapp_marketing_preferences.resumed'))
  end

  it 'finds the person by the WhatsApp user id when Meta hides the number' do
    create(:contact_inbox, contact: contact, inbox: inbox, source_id: 'BR.1234567890')
    perform('stop', wa_id: nil, user_id: 'BR.1234567890')

    expect(WhatsappMarketingPreference.opted_out?(contact)).to be(true)
  end

  it 'finds a Brazilian number saved with the other form of the ninth digit' do
    perform('stop', wa_id: '551187650001')

    expect(WhatsappMarketingPreference.opted_out?(contact)).to be(true)
  end

  it 'never creates a contact or a conversation, and never touches another account', :aggregate_failures do
    stranger = create(:contact, phone_number: '+5511900000009')

    expect { perform('stop', wa_id: '5511900000009') }.not_to(change { [Contact.count, Conversation.count, Message.count] })
    expect(WhatsappMarketingPreference.opted_out?(stranger)).to be(false)
  end

  it 'ignores other categories and values' do
    perform('stop', category: 'other')
    perform('pause')

    expect(WhatsappMarketingPreference.count).to eq(0)
  end
end

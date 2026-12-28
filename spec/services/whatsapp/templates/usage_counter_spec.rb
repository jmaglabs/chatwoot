require 'rails_helper'

RSpec.describe Whatsapp::Templates::UsageCounter do
  subject(:usage) { described_class.new(inbox: inbox).perform }

  let(:account) { create(:account) }
  let(:person) { create(:user, account: account) }
  let(:templates) do
    [{ 'name' => 'lembrete', 'language' => 'pt_BR' }, { 'name' => 'retorno', 'language' => 'pt_BR' },
     { 'name' => 'retorno', 'language' => 'en' }]
  end
  let(:inbox) { whatsapp_inbox(account, templates) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }

  def whatsapp_inbox(owner, list)
    channel = create(:channel_whatsapp, account: owner, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
    channel.update_columns(message_templates: list) # rubocop:disable Rails/SkipsModelValidations
    channel.inbox
  end

  def sent(name, language: 'pt_BR', to: conversation, at: 1.day.ago, **extra)
    create(:message, account: to.account, inbox: to.inbox, conversation: to, message_type: :outgoing, sender: person, created_at: at,
                     additional_attributes: { template_params: { name: name, language: language } }.merge(extra))
  end

  it 'counts what people sent, the last 90 days apart from the whole history, for each language' do
    2.times { sent('lembrete') }
    sent('lembrete', at: 91.days.ago)
    sent('retorno', language: 'en', at: 1.year.ago)

    expect(usage).to contain_exactly(
      { name: 'lembrete', language: 'pt_BR', recent_count: 2, total_count: 3 },
      { name: 'retorno', language: 'en', recent_count: 0, total_count: 1 }
    )
  end

  it 'leaves out automatic sends, campaigns and messages without a template' do
    sent('lembrete').update_columns(sender_type: nil, sender_id: nil) # rubocop:disable Rails/SkipsModelValidations
    sent('lembrete', campaign_id: 7)
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing, sender: person)

    expect(usage).to be_empty
  end

  it 'adds the sends of the other inboxes, but not of another account', :aggregate_failures do
    sent('lembrete', to: create(:conversation, account: account, inbox: whatsapp_inbox(account, templates)))
    other = create(:account)
    sent('lembrete', to: create(:conversation, account: other, inbox: whatsapp_inbox(other, templates)))

    expect(usage).to eq([{ name: 'lembrete', language: 'pt_BR', recent_count: 1, total_count: 1 }])
  end

  it 'never shows a template that this inbox does not have' do
    sent('segredo_da_outra_caixa', to: create(:conversation, account: account, inbox: whatsapp_inbox(account, [])))

    expect(usage).to be_empty
  end

  it 'reads the templates an API inbox keeps in its additional attributes' do
    api = create(:inbox, account: account, channel: create(:channel_api, account: account, additional_attributes: { message_templates: templates }))
    sent('lembrete')

    expect(described_class.new(inbox: api).perform).to eq([{ name: 'lembrete', language: 'pt_BR', recent_count: 1, total_count: 1 }])
  end

  it 'counts once for the whole account while the cache lasts', :aggregate_failures do
    allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
    sent('lembrete')
    expect(described_class.new(inbox: inbox).perform.first[:recent_count]).to eq(1)
    sent('lembrete')

    allow(Message).to receive(:unscoped).and_call_original
    expect(described_class.new(inbox: whatsapp_inbox(account, templates)).perform.first[:recent_count]).to eq(1)
    expect(Message).not_to have_received(:unscoped)

    travel_to(11.minutes.from_now) { expect(described_class.new(inbox: inbox).perform.first[:recent_count]).to eq(2) }
  end
end

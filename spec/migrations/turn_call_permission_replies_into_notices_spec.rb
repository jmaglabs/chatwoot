require 'rails_helper'
require Rails.root.join('db/migrate/20261223100000_turn_call_permission_replies_into_notices')

RSpec.describe TurnCallPermissionRepliesIntoNotices do
  let(:channel) { create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:inbox) { channel.inbox }
  let(:contact) { create(:contact, account: inbox.account, name: 'Maria Teste') }
  let(:conversation) { create(:conversation, account: inbox.account, inbox: inbox, contact: contact, created_at: 4.hours.ago) }

  before { travel_to Time.zone.local(2026, 12, 18, 12) }

  def saved_message(content, **attributes)
    create(:message, account: conversation.account, inbox: conversation.inbox, conversation: conversation,
                     message_type: :incoming, sender: contact, content: content, **attributes)
  end

  def migrate
    ActiveRecord::Migration.suppress_messages { described_class.new.up }
  end

  it 'turns each saved answer into a notice with the contact name' do
    saved = {
      '✅ Permitiu ligações da empresa até 25/12 09:14' => 'Maria Teste permitiu ligações da empresa até 25/12 09:14',
      '✅ Permitiu ligações da empresa (sem prazo)' => 'Maria Teste permitiu ligações da empresa (sem prazo)',
      '❌ Recusou ligações da empresa' => 'Maria Teste recusou ligações da empresa',
      '✅ Allowed calls from the business until 25/12 09:14' => 'Maria Teste allowed calls from the business until 25/12 09:14',
      '✅ Allowed calls from the business (no expiry)' => 'Maria Teste allowed calls from the business (no expiry)',
      '❌ Declined calls from the business' => 'Maria Teste declined calls from the business'
    }.map { |before, after| [saved_message(before), after] }

    2.times { migrate }

    raw = Message.connection.select_value("SELECT content_attributes #>> '{}' FROM messages WHERE id = #{saved.first.first.id}")
    expect(JSON.parse(raw)).to eq('whatsapp_call_permission' => { 'type' => 'reply' })
    saved.each do |message, text|
      expect(Message.find(message.id)).to have_attributes(message_type: 'activity', content: text, sender: nil, call_permission_reply?: true)
    end
  end

  it 'keeps the date and the id of the event' do
    message = saved_message('❌ Recusou ligações da empresa', source_id: 'wamid.REPLY')

    expect { migrate }.not_to(change { message.reload.slice(:source_id, :created_at, :conversation_id) })
  end

  # A new conversation waits since its creation.
  it 'stops the conversation from waiting when only saved answers made it wait' do
    saved_message('❌ Recusou ligações da empresa', created_at: 3.hours.ago)
    saved_message('✅ Permitiu ligações da empresa (sem prazo)', created_at: 2.hours.ago)
    answered = create(:conversation, account: inbox.account, inbox: inbox, contact: contact, created_at: 1.day.ago)
    answered.update!(waiting_since: nil)
    saved_message('❌ Recusou ligações da empresa', conversation: answered)

    expect { migrate }.to change { answered.reload.waiting_since }.from(Time.zone.now).to(nil)
    expect(conversation.reload.waiting_since).to be_nil
  end

  it 'keeps the conversation waiting since the first message the customer wrote' do
    saved_message('❌ Recusou ligações da empresa', created_at: 3.hours.ago)
    saved_message('Oi, tudo bem?', created_at: 2.hours.ago)
    other = create(:conversation, account: inbox.account, inbox: inbox, contact: contact, created_at: 3.hours.ago)
    saved_message('Alguém aí?', conversation: other, created_at: 3.hours.ago)
    saved_message('❌ Recusou ligações da empresa', conversation: other, created_at: 2.hours.ago)

    migrate

    expect(conversation.reload.waiting_since).to eq(2.hours.ago)
    expect(other.reload.waiting_since).to eq(3.hours.ago)
  end

  it 'keeps the conversation waiting since a bot handoff' do
    saved_message('Quero falar com alguém', created_at: 3.hours.ago)
    conversation.update!(waiting_since: 2.hours.ago)
    saved_message('❌ Recusou ligações da empresa', created_at: 1.hour.ago)

    expect { migrate }.not_to(change { conversation.reload.waiting_since })
  end

  it 'leaves what the customer wrote and the messages of the team' do
    messages = [
      saved_message('✅ Permitiu ligações da empresa até amanhã'), saved_message('Recusou ligações da empresa'),
      saved_message("❌ Recusou ligações da empresa\nmas pode escrever"),
      saved_message('❌ Recusou ligações da empresa', message_type: :outgoing, sender: create(:user, account: inbox.account))
    ]

    expect { migrate }.not_to(change { messages.map { |message| message.reload.attributes } })
  end

  it 'leaves the messages of other channels' do
    other = create(:message, message_type: :incoming, content: '❌ Recusou ligações da empresa')

    expect { migrate }.not_to(change { other.reload.attributes })
  end
end

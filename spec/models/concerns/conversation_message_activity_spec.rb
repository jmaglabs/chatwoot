require 'rails_helper'

RSpec.describe ConversationMessageActivity do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:agent) { create(:user, account: account) }
  let(:earlier) { 2.days.ago.change(usec: 0) }

  before { conversation.update_columns(last_activity_at: earlier, updated_at: earlier) } # rubocop:disable Rails/SkipsModelValidations

  def add_message(**attrs)
    create(:message, account: account, inbox: inbox, conversation: conversation, created_at: Time.current.change(usec: 0), **attrs.except(:created_at), **attrs.slice(:created_at))
  end

  describe 'last_activity_at' do
    it 'moves on a private note, and keeps the last public message' do
      note = add_message(message_type: :outgoing, private: true, sender: agent, content: 'Nota interna')

      conversation.reload
      expect(conversation.last_activity_at).to eq(note.created_at)
      expect(conversation.last_message_at).to be_nil
      expect(conversation.updated_at).to be > earlier
    end

    it 'moves on an activity message' do
      activity = add_message(message_type: :activity, content: 'Conversa resolvida por Fulano')

      expect(conversation.reload.last_activity_at).to eq(activity.created_at)
      expect(conversation.last_message_at).to be_nil
    end

    it 'sends the new value in the broadcast of a private note' do
      note = add_message(message_type: :outgoing, private: true, sender: agent, content: 'Nota interna')

      expect(note.push_event_data[:conversation][:last_activity_at]).to eq(note.created_at.to_i)
    end

    it 'never moves back on an old-dated note, and broadcasts the current value' do
      note = add_message(message_type: :outgoing, private: true, sender: agent, content: 'Nota antiga', created_at: 3.days.ago)

      expect(conversation.reload.last_activity_at).to eq(earlier)
      expect(conversation.updated_at).to be > earlier
      expect(note.push_event_data[:conversation][:last_activity_at]).to eq(earlier.to_i)
    end

    it 'keeps the message time of the AI readings on an action' do
      message = add_message(message_type: :incoming, content: 'Olá', created_at: 1.day.ago.change(usec: 0))
      add_message(message_type: :activity, content: 'Etiqueta adicionada por Fulano')

      expect(conversation.reload.message_time).to eq(message.created_at)
      expect(Conversation.with_message_time_in(1.hour.ago..)).not_to include(conversation)
      expect(Conversation.with_message_time_in(..1.hour.ago)).to include(conversation)
    end

    it 'moves on an incoming message' do
      message = add_message(message_type: :incoming, content: 'Olá')

      expect(conversation.reload.last_activity_at).to eq(message.created_at)
    end

    it 'moves on a public outgoing message' do
      message = add_message(message_type: :outgoing, private: false, sender: agent, content: 'Resposta')

      expect(conversation.reload.last_activity_at).to eq(message.created_at)
    end

    it 'moves on a template message' do
      message = add_message(message_type: :template, content: 'Modelo')

      expect(conversation.reload.last_activity_at).to eq(message.created_at)
    end

    it 'does not move when a message is edited' do
      message = add_message(message_type: :incoming, content: 'Olá')
      conversation.update_columns(last_activity_at: earlier) # rubocop:disable Rails/SkipsModelValidations

      message.update!(content: 'Olá, editado')

      expect(conversation.reload.last_activity_at).to eq(earlier)
    end
  end

  describe 'auto-resolve scopes' do
    let(:cutoff_minutes) { 60 }

    before { conversation.update_columns(waiting_since: nil) } # rubocop:disable Rails/SkipsModelValidations

    it 'finds a conversation without any message since the cutoff' do
      expect(Conversation.resolvable_all(cutoff_minutes)).to include(conversation)
      expect(Conversation.resolvable_not_waiting(cutoff_minutes)).to include(conversation)
    end

    it 'still waits after a recent private note' do
      add_message(message_type: :outgoing, private: true, sender: agent, content: 'Nota interna')

      expect(Conversation.resolvable_all(cutoff_minutes)).not_to include(conversation)
      expect(Conversation.resolvable_not_waiting(cutoff_minutes)).not_to include(conversation)
    end

    it 'still waits after a recent activity message, such as a reopening' do
      add_message(message_type: :activity, content: 'Conversa reaberta por Fulano')

      expect(Conversation.resolvable_all(cutoff_minutes)).not_to include(conversation)
    end
  end
end

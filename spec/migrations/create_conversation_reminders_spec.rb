# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('db/migrate/20261216120000_create_conversation_reminders')

RSpec.describe CreateConversationReminders do
  shared_examples 'reminder references' do
    it 'cascades account, conversation and recipient deletions and clears only the creator reference' do
      keys = ActiveRecord::Base.connection.foreign_keys(:conversation_reminders)
      expect(keys.map { |key| [key.column, key.to_table, key.on_delete] }).to contain_exactly(
        ['account_id', 'accounts', :cascade],
        ['conversation_id', 'conversations', :cascade],
        ['user_id', 'users', :cascade],
        ['created_by_id', 'users', :nullify]
      )
    end

    it 'keeps the reminder when the creator is removed, then removes it with the recipient' do
      creator = create(:user)
      reminder = create(:conversation_reminder, created_by: creator)

      creator.delete
      expect(reminder.reload.created_by_id).to be_nil
      reminder.user.delete
      expect(ConversationReminder.exists?(reminder.id)).to be(false)
    end
  end

  context 'with the loaded schema' do
    it_behaves_like 'reminder references'
  end

  context 'when the migration runs inside the test transaction' do
    before do
      ActiveRecord::Migration.suppress_messages do
        described_class.migrate(:down)
        described_class.migrate(:up)
      end
    end

    it_behaves_like 'reminder references'
  end
end

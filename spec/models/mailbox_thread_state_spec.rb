require 'rails_helper'

RSpec.describe MailboxThreadState do
  let(:account) { create(:account) }
  let(:user) { create(:user, account: account) }
  let(:conversation) { create(:conversation, account: account) }

  it 'only accepts spam or trash' do
    expect(build(:mailbox_thread_state, conversation: conversation, folder: 'spam')).to be_valid
    expect(build(:mailbox_thread_state, conversation: conversation, folder: 'inbox')).not_to be_valid
  end

  it 'keeps one state per thread and moves it between folders' do
    described_class.move!(conversation: conversation, folder: 'spam', user: user)
    state = described_class.move!(conversation: conversation, folder: 'trash', user: user)

    expect(described_class.where(conversation: conversation).count).to eq(1)
    expect(state).to have_attributes(folder: 'trash', moved_by: user, account_id: account.id)
    expect(state.moved_at).to be_present
  end

  it 'rejects a thread from another account' do
    state = build(:mailbox_thread_state, account: account, conversation: create(:conversation))

    expect(state).not_to be_valid
  end

  it 'is removed with its conversation and keeps the state when the mover is deleted' do
    state = described_class.move!(conversation: conversation, folder: 'trash', user: user)

    user.destroy!
    expect(state.reload.moved_by_id).to be_nil

    expect { conversation.destroy! }.to change(described_class, :count).by(-1)
  end
end

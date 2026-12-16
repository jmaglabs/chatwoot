require 'rails_helper'

RSpec.describe MailboxStar do
  let(:account) { create(:account) }
  let(:user) { create(:user, account: account) }
  let(:conversation) { create(:conversation, account: account) }

  it 'stars a thread once per user' do
    create(:mailbox_star, account: account, user: user, conversation: conversation)
    duplicate = build(:mailbox_star, account: account, user: user, conversation: conversation)

    expect(duplicate).not_to be_valid
    expect(build(:mailbox_star, account: account, user: create(:user, account: account), conversation: conversation)).to be_valid
  end

  it 'rejects a thread from another account' do
    star = build(:mailbox_star, account: account, user: user, conversation: create(:conversation))

    expect(star).not_to be_valid
    expect(star.errors[:conversation]).to be_present
  end

  it 'is removed with its conversation or user' do
    create(:mailbox_star, account: account, user: user, conversation: conversation)
    other = create(:mailbox_star, account: account, conversation: create(:conversation, account: account))

    expect { conversation.destroy! }.to change(described_class, :count).by(-1)
    expect { other.user.destroy! }.to change(described_class, :count).by(-1)
  end
end

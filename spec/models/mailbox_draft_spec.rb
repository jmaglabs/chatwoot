require 'rails_helper'

RSpec.describe MailboxDraft do
  let(:account) { create(:account) }
  let(:user) { create(:user, account: account) }
  let(:email_inbox) { create(:channel_email, account: account).inbox }
  let(:conversation) { create(:conversation, account: account, inbox: email_inbox) }

  it 'normalizes recipient lists' do
    draft = create(:mailbox_draft, account: account, user: user,
                                   to_emails: ['a@example.com, b@example.com', ' a@example.com '], cc_emails: 'c@example.com')

    expect(draft.to_emails).to eq(['a@example.com', 'b@example.com'])
    expect(draft.cc_emails).to eq(['c@example.com'])
    expect(draft.bcc_emails).to eq([])
  end

  it 'requires a thread for replies and forwards and copies its inbox' do
    expect(build(:mailbox_draft, account: account, user: user, mode: 'reply')).not_to be_valid

    draft = create(:mailbox_draft, account: account, user: user, mode: 'reply_all', conversation: conversation)
    expect(draft.inbox_id).to eq(email_inbox.id)
  end

  it 'only accepts email inboxes and threads from the same account' do
    expect(build(:mailbox_draft, account: account, user: user, inbox: create(:inbox, account: account))).not_to be_valid
    expect(build(:mailbox_draft, account: account, user: user, inbox: create(:channel_email).inbox)).not_to be_valid
    expect(build(:mailbox_draft, account: account, user: user, mode: 'reply', conversation: create(:conversation))).not_to be_valid
    expect(build(:mailbox_draft, account: account, user: user, mode: 'unknown')).not_to be_valid
  end

  it 'only forwards a message of the same thread' do
    message = create(:message, account: account, inbox: email_inbox, conversation: conversation)
    other_message = create(:message, account: account, inbox: email_inbox, conversation: create(:conversation, account: account, inbox: email_inbox))

    expect(build(:mailbox_draft, account: account, user: user, mode: 'forward', conversation: conversation, forwarded_message: message)).to be_valid
    expect(build(:mailbox_draft, account: account, user: user, mode: 'forward', conversation: conversation,
                                 forwarded_message: other_message)).not_to be_valid
  end

  it 'limits recipients' do
    draft = build(:mailbox_draft, account: account, user: user, to_emails: Array.new(51) { |i| "user#{i}@example.com" })

    expect(draft).not_to be_valid
    expect(draft.errors[:to_emails]).to be_present
  end

  it 'is removed with its user, inbox or conversation' do
    create(:mailbox_draft, account: account, user: user)
    create(:mailbox_draft, account: account, user: create(:user, account: account), inbox: email_inbox)
    create(:mailbox_draft, account: account, user: create(:user, account: account), mode: 'reply', conversation: conversation)

    expect { conversation.destroy! }.to change(described_class, :count).by(-1)
    expect { email_inbox.destroy! }.to change(described_class, :count).by(-1)
    expect { user.destroy! }.to change(described_class, :count).by(-1)
  end

  it 'is removed with its account' do
    create(:mailbox_draft, account: account, user: user)

    expect { account.destroy! }.to change(described_class, :count).by(-1)
  end
end

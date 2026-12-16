require 'rails_helper'

RSpec.describe Conversations::ChannelRule do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:email_inbox) { create(:channel_email, account: account).inbox }
  let!(:chat) { create(:conversation, account: account, inbox: inbox) }
  let!(:mail) { create(:conversation, account: account, inbox: email_inbox) }

  it 'splits conversations into channel and email conversations' do
    expect(described_class.channels(account.conversations, account)).to contain_exactly(chat)
    expect(described_class.email(account.conversations, account)).to contain_exactly(mail)
  end

  it 'tells whether a conversation belongs to an email inbox' do
    expect(described_class.email_conversation?(mail)).to be(true)
    expect(described_class.email_conversation?(chat)).to be(false)
    expect(described_class.email_conversation?(nil)).to be(false)
  end

  it 'is the rule the reports use' do
    expect(Reports::ChannelScope.email_inbox_ids(account).map(&:id)).to contain_exactly(email_inbox.id)
  end
end

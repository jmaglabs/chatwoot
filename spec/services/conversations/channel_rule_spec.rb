require 'rails_helper'

RSpec.describe Conversations::ChannelRule do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:email_inbox) { create(:channel_email, account: account).inbox }
  let!(:chat) { create(:conversation, account: account, inbox: inbox) }
  let!(:mail) { create(:conversation, account: account, inbox: email_inbox) }

  include_context 'with Twilio voice encryption'

  it 'splits conversations into channel and email conversations' do
    expect(described_class.channels(account.conversations, account)).to contain_exactly(chat)
    expect(described_class.email(account.conversations, account)).to contain_exactly(mail)
  end

  it 'keeps the conversations of phone calls out of both, without touching the email ones' do
    phone_inbox = create(:channel_twilio_voice, account: account).inbox
    phone = create(:conversation, account: account, inbox: phone_inbox)

    expect(described_class.channels(account.conversations, account)).to contain_exactly(chat)
    expect(described_class.email(account.conversations, account)).to contain_exactly(mail)
    expect(described_class.without_phone(account.conversations, account)).to contain_exactly(chat, mail)
    expect(described_class.without_email(account.conversations, account)).to contain_exactly(chat, phone)
    expect([phone, chat, mail, nil].map { |item| described_class.phone_conversation?(item) }).to eq([true, false, false, false])
    expect(described_class.email_conversation?(phone)).to be(false)
    expect(Reports::ChannelScope.email_inbox_ids(account).map(&:id)).to contain_exactly(email_inbox.id)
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

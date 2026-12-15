require 'rails_helper'

RSpec.describe SupportTriage::MessageJob do
  let(:account) { create(:account) }
  let(:bot) { create(:agent_bot, account: account, outgoing_url: nil) }
  let(:channel) { create(:channel_api, account: account) }
  let(:inbox) { channel.inbox }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, status: :pending) }
  let(:contact_message) do
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming,
                     sender: conversation.contact, content: 'Can somebody check a delivery issue?')
  end

  around do |example|
    with_modified_env(CRM_TRIAGE_PILOT_INBOX_ID: inbox.id.to_s, CRM_TRIAGE_PILOT_BOT_ID: bot.id.to_s) { example.run }
  end

  before { create(:agent_bot_inbox, inbox: inbox, agent_bot: bot) }

  it 'opens one case, acknowledges the test contact and sends the staff reply once' do
    described_class.perform_now(contact_message.id)
    described_class.perform_now(contact_message.id)
    item = SupportCase.find_by!(source_message: contact_message)

    expect(SupportCase.where(conversation: conversation).count).to eq(1)
    expect(conversation.messages.outgoing.where(sender: bot).count).to eq(1)

    staff = create(:user, account: account, role: :administrator)
    item.resolve!(resolution: 'Our team confirmed the delivery.', user: staff)
    perform_enqueued_jobs(only: SupportTriage::ReplyJob)
    SupportTriage::ReplyJob.perform_now(item.id)
    SupportTriage::ReplyJob.perform_now(item.id)

    expect(conversation.messages.outgoing.where(sender: bot).pluck(:content))
      .to contain_exactly(I18n.t('crm_triage.human_review', locale: account.locale), 'Our team confirmed the delivery.')
  end

  it 'does not act when the inbox is outside the configured pilot' do
    message = contact_message
    with_modified_env(CRM_TRIAGE_PILOT_INBOX_ID: (inbox.id + 1).to_s) { described_class.perform_now(message.id) }

    expect(SupportCase.where(conversation: conversation)).to be_empty
    expect(conversation.messages.outgoing.where(sender: bot)).to be_empty
  end

  it 'sends an approved FAQ answer and leaves the case queue empty' do
    answer = instance_double(SupportTriage::FaqAnswer, perform: 'We open at 9 AM.')
    allow(SupportTriage::FaqAnswer).to receive(:new).and_return(answer)
    described_class.perform_now(contact_message.id)

    expect(SupportCase.where(conversation: conversation)).to be_empty
    expect(conversation.messages.outgoing.where(sender: bot).pluck(:content)).to eq(['We open at 9 AM.'])
  end
end

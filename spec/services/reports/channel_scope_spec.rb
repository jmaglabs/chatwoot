require 'rails_helper'

RSpec.describe Reports::ChannelScope do
  let(:account) { create(:account) }
  let(:web_inbox) { create(:inbox, account: account) }
  let(:email_inbox) { create(:channel_email, account: account).inbox }
  let!(:web_conversation) { create(:conversation, account: account, inbox: web_inbox) }
  let!(:email_conversation) { create(:conversation, account: account, inbox: email_inbox) }
  let!(:imported_conversation) { create(:conversation, account: account, inbox: email_inbox) }
  let!(:web_message) { create(:message, account: account, inbox: web_inbox, conversation: web_conversation, message_type: :incoming) }
  let!(:email_message) do
    create(:message, account: account, inbox: email_inbox, conversation: email_conversation, message_type: :incoming,
                     content_attributes: { email: { date: 5.minutes.ago.iso8601 } })
  end
  let!(:imported_message) do
    create(:message, account: account, inbox: email_inbox, conversation: imported_conversation, message_type: :incoming,
                     content_attributes: { email: { date: 3.days.ago.iso8601 } })
  end

  def ids_for(relation, mode, **)
    described_class.filter(relation, account: account, mode: mode, **).pluck(:id)
  end

  describe '.normalize' do
    it 'keeps known modes and falls back to channels' do
      expect(described_class.normalize('email')).to eq('email')
      expect(described_class.normalize('all')).to eq('all')
      expect(described_class.normalize(nil)).to eq('channels')
      expect(described_class.normalize('drop table')).to eq('channels')
    end
  end

  describe '.filter' do
    let(:conversations) { account.conversations }
    let(:messages) { account.messages.incoming }

    it 'leaves the relation unchanged without a mode' do
      expect(ids_for(conversations, nil)).to contain_exactly(web_conversation.id, email_conversation.id, imported_conversation.id)
    end

    it 'counts only conversation channels in channels mode' do
      expect(ids_for(conversations, 'channels')).to contain_exactly(web_conversation.id)
      expect(ids_for(messages, 'channels')).to contain_exactly(web_message.id)
    end

    it 'counts only email inboxes, without imported history, in email mode' do
      expect(ids_for(conversations, 'email')).to contain_exactly(email_conversation.id)
      expect(ids_for(messages, 'email')).to contain_exactly(email_message.id)
    end

    it 'counts every inbox, without imported history, in all mode' do
      expect(ids_for(conversations, 'all')).to contain_exactly(web_conversation.id, email_conversation.id)
      expect(ids_for(messages, 'all')).to contain_exactly(web_message.id, email_message.id)
    end

    it 'shows a chosen email inbox in channels mode, without imported history' do
      expect(ids_for(email_inbox.conversations, 'channels', inbox_selected: true)).to contain_exactly(email_conversation.id)
    end

    it 'ignores email dates that are not ISO timestamps' do
      imported_message.update!(content_attributes: { email: { date: 'Wed, 10 Dec 2026 10:00:00 -0300' } })

      expect(ids_for(conversations, 'email')).to contain_exactly(email_conversation.id, imported_conversation.id)
    end

    it 'reads content attributes saved as a plain JSON object' do
      Message.where(id: imported_message.id)
             .update_all(%(content_attributes = '{"email":{"date":"2020-01-01T00:00:00Z"}}'::json)) # rubocop:disable Rails/SkipsModelValidations

      expect(ids_for(conversations, 'email')).to contain_exactly(email_conversation.id)
    end

    it 'filters reporting events, keeping events without an inbox or conversation in channels mode' do
      web_event = create(:reporting_event, account: account, inbox: web_inbox, conversation: web_conversation)
      email_event = create(:reporting_event, account: account, inbox: email_inbox, conversation: email_conversation)
      create(:reporting_event, account: account, inbox: email_inbox, conversation: imported_conversation)
      loose_event = create(:reporting_event, account: account, inbox: nil, conversation: nil)

      expect(ids_for(account.reporting_events, 'channels')).to contain_exactly(web_event.id, loose_event.id)
      expect(ids_for(account.reporting_events, 'email')).to contain_exactly(email_event.id)
      expect(ids_for(account.reporting_events, 'all')).to contain_exactly(web_event.id, email_event.id, loose_event.id)
    end

    it 'filters CSAT responses through their conversation' do
      web_csat = create(:csat_survey_response, account: account, conversation: web_conversation)
      email_csat = create(:csat_survey_response, account: account, conversation: email_conversation)

      expect(ids_for(account.csat_survey_responses, 'channels')).to contain_exactly(web_csat.id)
      expect(ids_for(account.csat_survey_responses, 'email')).to contain_exactly(email_csat.id)
    end
  end
end

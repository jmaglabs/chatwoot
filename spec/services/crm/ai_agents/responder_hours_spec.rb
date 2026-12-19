require 'rails_helper'

# Hours and entry filters of an AI agent (Crm::AiAgents::OutOfHours, Crm::AiAgents::EntryFilter).
RSpec.describe Crm::AiAgents::Responder do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account, ai_reply_limit: 5) }
  let(:week) { [nil] + Array.new(5) { { 'start' => '08:00', 'end' => '18:00' } } + [nil] }
  let!(:agent) do
    create(:crm_ai_agent, account: account, name: 'Luna', schedule: week, out_of_hours_message: 'Voltamos às 8h.').tap do |item|
      item.crm_ai_agent_inboxes.create!(inbox: inbox)
    end
  end
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:client) { instance_double(Crm::Ai::Client, chat: Crm::Ai::Result.success(content: 'Olá!', tool_calls: [], usage: nil)) }
  let(:zone) { ActiveSupport::TimeZone['America/Sao_Paulo'] }

  before { allow(Crm::Ai::Client).to receive(:new).and_return(client) }

  def says(text)
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming,
                     sender: conversation.contact, content: text)
  end

  def rows(source)
    CrmOutboundMessage.where(conversation: conversation, source_type: source)
  end

  context 'when the agent is closed' do
    before { travel_to(zone.parse('2026-12-19 22:00')) } # Saturday

    it 'tells the customer once, answers at the next opening and records why' do
      first = says('Oi')
      described_class.new(first).perform
      second = says('Alguém aí?')
      described_class.new(second).perform

      expect(client).not_to have_received(:chat)
      expect(rows('ai_closed').pluck(:content, :source_id)).to eq([['Voltamos às 8h.', first.id]])
      expect(rows('ai_agent')).to be_empty
      opening = zone.parse('2026-12-21 08:00')
      at_opening = enqueued_jobs.select do |job|
        job[:job] == Crm::AiAgents::MessageJob && job[:at] && (Time.zone.at(job[:at]) - opening).abs < 10
      end
      expect(at_opening.size).to eq(2)
      run = CrmAiRun.where(source_id: first.id).last
      expect(run).to have_attributes(outcome: 'not_used')
      expect(run.steps.pluck('type')).to eq(%w[closed not_used])
    end

    it 'answers at the opening, and the notice did not count as an answer' do
      message = says('Oi')
      described_class.new(message).perform

      travel_to(zone.parse('2026-12-21 08:00:05'))
      described_class.new(message).perform

      expect(client).to have_received(:chat).once
      expect(rows('ai_agent').pluck(:source_id)).to eq([message.id])
    end

    it 'does not send its notice when the inbox already sent the out of office message' do
      inbox.update!(out_of_office_message: 'Fora do expediente.')
      create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :template, content: 'Fora do expediente.')

      described_class.new(says('Oi')).perform

      expect(rows('ai_closed')).to be_empty
    end

    it 'sends no notice without a message' do
      agent.update!(out_of_hours_message: nil)

      described_class.new(says('Oi')).perform

      expect(rows('ai_closed')).to be_empty
      expect(client).not_to have_received(:chat)
    end
  end

  it 'answers in its hours' do
    travel_to(zone.parse('2026-12-21 10:00')) { described_class.new(says('Oi')).perform }

    expect(client).to have_received(:chat).once
  end

  it 'does not take a new conversation that its filters leave out' do
    agent.update!(schedule: nil, filters: { 'keywords' => ['boleto'] })

    described_class.new(says('Oi')).perform

    expect(client).not_to have_received(:chat)
    expect(CrmAiRun.last.steps).to eq([{ 'type' => 'not_used', 'reason' => 'filtered' }])
  end
end

# frozen_string_literal: true

require 'rails_helper'

# Curador, Auditor and Treinador read the conversations of an AI agent that has its own AI with
# the main AI of the account and then its reserves, in the order of Geral, never with the AI of
# the agent. The providers are faked over HTTP (no paid call).
RSpec.describe 'The AI of Curador, Auditor and Treinador' do # rubocop:disable RSpec/DescribeClass
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let(:now) { Time.zone.parse('2026-12-17 15:00:00') }
  let(:main_key) { create(:crm_ai_provider_key, account: account, provider: 'anthropic', api_key: 'fixture-anthropic-main') }
  let(:reserve_key) { create(:crm_ai_provider_key, account: account, provider: 'gemini', api_key: 'fixture-gemini-reserve') }
  let!(:setting) do
    create(:crm_ai_setting, :active, account: account, self_learning_enabled: true).tap do |row|
      row.update!(ai_chain: [{ provider: 'anthropic', key_id: main_key.id, model: 'claude-sonnet-5-5' },
                             { provider: 'gemini', key_id: reserve_key.id, model: 'gemini-3.5-flash-lite' }])
    end
  end
  let!(:agent) do
    create(:crm_ai_provider_key, account: account, provider: 'openai', api_key: 'fixture-openai-agent')
    create(:crm_ai_agent, account: account, provider: 'openai', model: 'gpt-6-luna', instructions: 'Seja cordial.')
  end
  let!(:agent_ai) { stub_request(:post, %r{\Ahttps://api\.openai\.com/}).to_return(status: 500) }

  around do |example|
    WebMock.disable_net_connect!
    example.run
  ensure
    WebMock.disable_net_connect!(allow_localhost: true)
  end

  before do
    2.times { answered_by_the_agent }
    allow(CrmAiAgent).to receive(:for_conversation).and_return(agent)
  end

  # A resolved conversation of the day that the agent answered and handed to a person, who replied.
  def answered_by_the_agent
    conversation = create(:conversation, account: account)
    say(conversation, :incoming, '[TESTE] Vocês trocam?')
    say(conversation, :outgoing, '[TESTE] Vou passar para a equipe.', sender: agent.agent_bot)
    say(conversation, :outgoing, '[TESTE] Trocamos em até 30 dias.', sender: create(:user, account: account))
    create(:crm_ai_handoff, account: account, conversation: conversation, crm_ai_agent: agent, reason: 'requested_by_ai',
                            created_at: now - 2.hours)
    conversation.update_columns(status: Conversation.statuses[:resolved], updated_at: now - 1.hour) # rubocop:disable Rails/SkipsModelValidations
  end

  def say(conversation, type, text, **sender)
    create(:message, conversation: conversation, account: account, inbox: conversation.inbox, message_type: type, content: text,
                     created_at: now - 3.hours, **sender)
  end

  def json(status, body)
    { status: status, body: body.to_json, headers: { 'Content-Type' => 'application/json' } }
  end

  def main_without_credit
    stub_request(:post, %r{\Ahttps://api\.anthropic\.com/}).to_return(
      json(400, type: 'error', error: { type: 'invalid_request_error', message: 'Your credit balance is too low to access the Anthropic API.' })
    )
  end

  def reserve(status, body)
    stub_request(:post, %r{\Ahttps://generativelanguage\.googleapis\.com/}).to_return(json(status, body))
  end

  def reserve_answers
    reserve(200, candidates: [{ content: { role: 'model', parts: [{ text: '{}' }] }, finishReason: 'STOP' }],
                 usageMetadata: { promptTokenCount: 1000, candidatesTokenCount: 500 })
  end

  def calls
    CrmAiUsage.order(:id).pluck(:feature, :provider, :model, :status)
  end

  readers = {
    'self_learning' => ->(account, now, run) { Crm::Ai::SelfLearning.new(account, now: now).perform(run: run) },
    'daily_audit' => lambda do |account, now, run|
      CrmAiAuditSetting.for!(account).update!(enabled: true)
      CrmAiSetting.where(account_id: account.id).update_all(self_learning_enabled: false) # rubocop:disable Rails/SkipsModelValidations
      Crm::Ai::DailyAudit.new(account.reload, date: now.to_date, now: now).perform(run: run)
    end,
    'instruction_coach' => ->(account, now, run) { Crm::Ai::InstructionCoach.new(account, now: now).perform(run: run) }
  }

  readers.each do |feature, read|
    it "gives #{feature} the main AI, then the reserve, with the cost in the model that answered" do
      asked = main_without_credit
      reserve_answers
      run = CrmAiBackgroundRun.new(account: account, kind: feature, started_at: now)

      read.call(account, now, run)

      # The main key rests after it was refused: the next conversation goes straight to the reserve.
      expect(calls).to eq([[feature, 'anthropic', 'claude-sonnet-5-5', 'error'], [feature, 'gemini', 'gemini-3.5-flash-lite', 'ok'],
                           [feature, 'gemini', 'gemini-3.5-flash-lite', 'ok']])
      expect(CrmAiUsage.where(status: 'ok').pluck(:cost_cents)).to all(be_positive)
      expect(CrmAiUsage.find_by(status: 'error').cost_cents).to be_zero
      expect(asked).to have_been_requested.once
      expect(agent_ai).not_to have_been_requested
    end

    it "stops #{feature} at the first conversation when all of them refuse, though the AI of the agent works" do
      main_without_credit
      reserve(401, error: { message: 'bad key' })

      read.call(account, now, CrmAiBackgroundRun.new(account: account, kind: feature, started_at: now))

      expect(calls.map(&:second)).to eq(%w[anthropic gemini])
      expect(agent_ai).not_to have_been_requested
    end

    it "does not start #{feature} without a main AI, though the AI of the agent works" do
      setting.update!(ai_chain: [])
      run = CrmAiBackgroundRun.new(account: account, kind: feature, started_at: now)

      read.call(account, now, run)

      expect(Crm::AiTeam.blocked_reason(account)).to eq(:provider_missing)
      expect(Crm::Ai::Client.account_blocked_reason(account)).to be_nil
      expect(run.skip_reason).to eq('provider_missing')
      expect(calls).to eq([])
    end
  end
end

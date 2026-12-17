require 'rails_helper'

RSpec.describe Crm::Ai::Evolution do
  let(:account) { create(:account) }
  let(:now) { Time.zone.parse('2026-12-17 12:00') }
  let(:agent) { create(:crm_ai_agent, account: account, name: 'Assistente') }
  let(:conversation) { create(:conversation, account: account) }

  def summary(days: 30)
    described_class.new(account, days: days, now: now).summary
  end

  def agent_call(status, at:, error_code: nil, source: agent, **)
    create(:crm_ai_usage, account: account, feature: 'agent', status: status, error_code: error_code,
                          source_type: source&.class&.name, source_id: source&.id, created_at: at, **)
  end

  def handoff(reason, at:, **)
    create(:crm_ai_handoff, account: account, crm_ai_agent: agent, reason: reason, created_at: at, **)
  end

  describe 'period' do
    it 'accepts 7, 30 and 90 days and falls back to 30' do
      expect(summary(days: 7)[:period]).to eq(days: 7, from: now - 7.days, to: now)
      expect(summary(days: '90')[:period][:days]).to eq(90)
      expect(summary(days: 15)[:period][:days]).to eq(30)
      expect(summary(days: nil)[:period][:days]).to eq(30)
    end
  end

  describe 'agents' do
    it 'counts replies, errors, blocked calls and handoffs in this and the previous period' do
      agent
      create(:crm_ai_agent, account: account, name: 'Zeca')
      2.times { agent_call('ok', at: now - 1.day) }
      agent_call('error', at: now - 2.days, error_code: 'timeout')
      agent_call('blocked_budget', at: now - 3.days)
      agent_call('blocked_provider', at: now - 3.days)
      agent_call('ok', at: now - 40.days)
      agent_call('ok', at: now - 70.days)
      handoff('customer_asked', at: now - 1.day)
      handoff('reply_limit', at: now - 2.days)
      handoff('customer_asked', at: now - 45.days)

      agents = summary[:agents]

      expect(agents.pluck(:name)).to eq(%w[Assistente Zeca])
      expect(agents.first[:current]).to include(replies: 2, errors: 1, blocked: 2, handoffs: 2)
      expect(agents.first[:current][:handoffs_by_reason]).to include('customer_asked' => 1, 'reply_limit' => 1, 'manual' => 0)
      expect(agents.first[:previous]).to include(replies: 1, errors: 0, blocked: 0, handoffs: 1)
      expect(agents.last[:current]).to include(replies: 0, errors: 0, blocked: 0, handoffs: 0)
    end

    it 'ignores calls of other features and sources' do
      agent
      create(:crm_ai_usage, account: account, feature: 'reply_suggestion', status: 'ok', created_at: now - 1.day,
                            source_type: 'CrmAiAgent', source_id: agent.id)
      agent_call('ok', at: now - 1.day, source: nil)

      expect(summary[:agents].first[:current][:replies]).to eq(0)
    end
  end

  describe 'failures' do
    it 'lists handoffs (but not manual ones) and failed calls, newest first' do
      handoff('requested_by_ai', at: now - 3.hours, summary: 'a' * 400, conversation: conversation)
      handoff('manual', at: now - 2.hours)
      agent_call('error', at: now - 1.hour, error_code: 'rate_limited', conversation: conversation)
      create(:crm_ai_usage, account: account, feature: 'classify_reply', status: 'error', error_code: 'timeout', created_at: now - 4.hours)
      agent_call('ok', at: now - 1.hour)

      failures = summary[:failures]

      expect(failures.pluck(:kind)).to eq(%w[error handoff error])
      expect(failures.first).to include(feature: 'agent', error_code: 'rate_limited', agent_name: 'Assistente',
                                        conversation_display_id: conversation.display_id)
      expect(failures.second).to include(reason: 'requested_by_ai', agent_name: 'Assistente', conversation_display_id: conversation.display_id)
      expect(failures.second[:summary].length).to eq(300)
      expect(failures.third).to include(feature: 'classify_reply', error_code: 'timeout', agent_name: nil, conversation_display_id: nil)
    end

    it 'keeps a failed call whose conversation was deleted' do
      agent_call('error', at: now - 1.hour, error_code: 'timeout', conversation_id: 999_999_999)

      expect(summary[:failures].first).to include(kind: 'error', conversation_display_id: nil)
    end

    it 'leaves out failures before the period' do
      handoff('customer_asked', at: now - 10.days)
      agent_call('error', at: now - 10.days, error_code: 'timeout')

      expect(summary(days: 7)[:failures]).to be_empty
      expect(summary(days: 30)[:failures].size).to eq(2)
    end

    it 'shows at most 50 failures' do
      create_list(:crm_ai_usage, 51, account: account, status: 'error', error_code: 'timeout', created_at: now - 1.hour)

      expect(summary[:failures].size).to eq(50)
    end
  end

  describe 'errors by code' do
    it 'counts the failed calls of the period by feature and code, biggest first' do
      2.times { agent_call('error', at: now - 1.day, error_code: 'timeout') }
      agent_call('error', at: now - 1.day, error_code: 'rate_limited')
      agent_call('error', at: now - 40.days, error_code: 'rate_limited')
      create(:crm_ai_usage, account: account, feature: 'router', status: 'error', error_code: 'timeout', created_at: now - 1.day)

      expect(summary[:errors_by_code]).to eq([
                                               { feature: 'agent', error_code: 'timeout', count: 2 },
                                               { feature: 'agent', error_code: 'rate_limited', count: 1 },
                                               { feature: 'router', error_code: 'timeout', count: 1 }
                                             ])
    end
  end

  it 'never reads another account' do
    other = create(:account)
    other_agent = create(:crm_ai_agent, account: other, name: 'Outro')
    create(:crm_ai_usage, account: other, status: 'error', error_code: 'timeout', created_at: now - 1.day,
                          source_type: 'CrmAiAgent', source_id: other_agent.id)
    create(:crm_ai_handoff, account: other, crm_ai_agent: other_agent, created_at: now - 1.day)

    result = summary

    expect(result[:agents]).to be_empty
    expect(result[:failures]).to be_empty
    expect(result[:errors_by_code]).to be_empty
  end
end

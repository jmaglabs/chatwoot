require 'rails_helper'

RSpec.describe Crm::Ai::AuditReport do
  include_context 'with Twilio voice encryption'

  let(:account) { create(:account, locale: 'pt_BR') }
  let(:date) { Date.new(2026, 12, 19) }
  let(:ana) { create(:user, account: account, name: 'Ana Teste', display_name: 'Ana Teste', email: 'ana.teste@example.com') }
  let(:bia) { create(:user, account: account, name: 'Bia Teste', display_name: 'Bia Teste', email: 'bia.teste@example.com') }
  let(:ai_agent) { create(:crm_ai_agent, account: account, name: 'Assistente Teste') }
  let(:criteria) { CrmAiAuditCriterion.where(account_id: account.id).ordered.to_a }

  before { CrmAiAuditSetting.for!(account) }

  def review(score:, agent: nil, on: date, **attributes)
    conversation = create(:conversation, account: account)
    ai = attributes[:handled_by] == 'ai'
    create(:crm_ai_audit_review, account: account, report_date: on, subject: conversation, conversation: conversation,
                                 agent_id: agent&.id, crm_ai_agent_id: ai ? ai_agent.id : nil,
                                 score: score, scores: { criteria[0].id.to_s => score }, **attributes)
  end

  it 'gives the day by attendant, by criterion and the low scores, weakest attendant first' do
    review(score: 9, agent: ana)
    low = review(score: 4, agent: bia, improvement: 'Ofereça o próximo passo.', excerpt: 'Ok.', summary: 'Faltou o próximo passo.')
    review(score: 8, handled_by: 'ai')
    review(score: 2, agent: ana, on: date - 1)

    payload = described_class.new(account, date: date).payload

    expect(payload).to include(date: '2026-12-19', overall: 7.0)
    expect(payload[:criteria]).to eq([{ id: criteria[0].id, name: 'Cordialidade', scale: 'score', score: 7.0 }])
    expect(payload[:agents].map { |row| [row[:type], row[:name], row[:score]] })
      .to eq([['human', 'Bia Teste', 4.0], ['ai', 'Assistente Teste', 8.0], ['human', 'Ana Teste', 9.0]])
    expect(payload[:agents].first[:tips]).to eq([{ review_id: low.id, score: 4.0, channel: 'conversation',
                                                   conversation_id: low.conversation.display_id,
                                                   text: 'Ofereça o próximo passo.', excerpt: 'Ok.' }])
    expect(payload[:low].pluck(:review_id, :agent_name)).to eq([[low.id, 'Bia Teste']])
    expect(payload[:days]).to eq(%w[2026-12-19 2026-12-18])
  end

  it 'counts calls without a transcript, missed calls and callbacks' do
    inbox = create(:channel_twilio_voice, account: account).inbox
    call = create(:twilio_voice_call, inbox: inbox, status: 'missed')
    create(:crm_ai_audit_review, account: account, report_date: date, subject: call, channel: 'call', status: 'no_transcript',
                                 score: nil, call_data: { 'missed' => true, 'callback' => false })

    expect(described_class.new(account, date: date).payload[:totals])
      .to include(calls: 1, no_transcript: 1, missed_calls: 1, callbacks: 0, conversations: 0)
  end

  it 'counts apart the conversations without a score, which are not of an attendant' do
    review(score: 9, agent: ana)
    review(score: nil, agent: bia, status: 'no_customer')
    review(score: nil, agent: bia, status: 'not_applicable')

    payload = described_class.new(account, date: date).payload
    expect(payload[:totals]).to include(conversations: 1, no_customer: 1, not_applicable: 1, errors: 0)
    expect(payload[:agents].pluck(:name)).to eq(['Ana Teste'])
  end

  it 'shows only the reviews of one attendant' do
    review(score: 9, agent: ana)
    review(score: 4, agent: bia)

    expect(described_class.new(account, date: date, agent_id: ana.id).payload[:agents].pluck(:name)).to eq(['Ana Teste'])
  end

  it 'gives the evolution of the scores day by day' do
    travel_to Time.zone.local(2026, 12, 20, 12) do
      review(score: 9, agent: ana)
      review(score: 5, handled_by: 'ai')
      review(score: 6, agent: ana, on: date - 1)

      expect(described_class.evolution(account, days: 7)).to eq(
        [{ date: '2026-12-18', overall: 6.0, human: 6.0, ai: nil, reviews: 1 },
         { date: '2026-12-19', overall: 7.0, human: 9.0, ai: 5.0, reviews: 2 }]
      )
    end
  end
end

require 'rails_helper'

# Every AI call is a stub: no provider is called.
RSpec.describe Crm::Ai::DailyAudit do
  include_context 'with Twilio voice encryption'

  let(:account) { create(:account, locale: 'pt_BR') }
  let(:date) { Date.new(2026, 12, 19) }
  let(:day) { Time.find_zone('America/Sao_Paulo').local(2026, 12, 19, 14) }
  let(:client) { instance_double(Crm::Ai::Client) }
  let(:attendant) { create(:user, account: account, role: :agent) }
  let!(:setting) { CrmAiAuditSetting.for!(account).tap { |row| row.update!(enabled: true) } }
  let(:criteria) { CrmAiAuditCriterion.where(account_id: account.id).ordered.to_a }

  let!(:curator) { create(:crm_ai_setting, :active, account: account) }

  before do
    allow(Crm::Ai::Client).to receive_messages(new: client, account_blocked_reason: nil)
  end

  # Courtesy 8 (weight 2), response time 6 (2), solved yes (3), script n/a, next step no (1).
  def answer(rule: nil, summary: 'Atendimento educado, mas sem próximo passo.')
    scores = { criteria[0].id.to_s => 8, criteria[1].id.to_s => 6, criteria[2].id.to_s => true, criteria[3].id.to_s => nil,
               criteria[4].id.to_s => false }
    Crm::Ai::Result.success(content: { scores: scores, summary: summary, improvement: 'Diga o que acontece depois.',
                                       excerpt: 'Pode ligar no (11) 98765-4321 ou escrever para ana@exemplo.com', rule: rule }.to_json,
                            usage: nil)
  end

  # Resolved, unless told otherwise.
  def conversation_with(sender:, at: day, status: :resolved)
    conversation = create(:conversation, account: account)
    create(:message, conversation: conversation, account: account, inbox: conversation.inbox, content: 'Meu pedido atrasou',
                     created_at: at)
    create(:message, conversation: conversation, account: account, inbox: conversation.inbox, message_type: :outgoing,
                     sender: sender, content: 'Vou verificar para você.', created_at: at + 1.minute)
    conversation.tap { |row| row.update_columns(status: status) } # rubocop:disable Rails/SkipsModelValidations
  end

  it 'rates the day of each attendant with the weighted criteria and masks personal data' do
    conversation = conversation_with(sender: attendant)
    conversation_with(sender: attendant, at: day - 1.day)
    allow(client).to receive(:chat).and_return(answer)
    run = CrmAiBackgroundRun.new(account: account, kind: 'daily_audit', started_at: Time.current)

    expect(described_class.new(account, date: date).perform(run: run)).to eq(1)

    review = CrmAiAuditReview.sole
    # (8*2 + 6*2 + 10*3 + 0*1) / 8 = 7.25
    expect(review).to have_attributes(subject: conversation, handled_by: 'human', agent_id: attendant.id, channel: 'conversation',
                                      status: 'rated', score: 7.3, report_date: date)
    expect(review.scores.keys).not_to include(criteria[3].id.to_s)
    expect(review.excerpt).to eq('Pode ligar no *** ou escrever para ***')
    expect(run).to have_attributes(items_processed: 1, items_created: 0, details: { 'conversations' => 1 })
    expect(Crm::Ai::Client).to have_received(:new).with(account: account, feature: 'daily_audit', source: conversation,
                                                        conversation: conversation, provider: an_instance_of(Crm::Ai::AccountProvider))
    expect(client).to have_received(:chat).with(hash_including(prompt: include('Human agent: Vou verificar para você.')))
  end

  it 'turns a mistake of an AI agent into an instruction that waits for approval' do
    ai_agent = create(:crm_ai_agent, account: account)
    conversation = conversation_with(sender: ai_agent.agent_bot)
    allow(client).to receive(:chat).and_return(answer(rule: { title: 'Prazo de entrega', content: 'Sempre informe o prazo de entrega.' }))

    described_class.new(account, date: date).perform

    expect(CrmAiAuditReview.sole).to have_attributes(handled_by: 'ai', crm_ai_agent_id: ai_agent.id, agent_id: nil)
    expect(CrmKnowledgeSuggestion.sole).to have_attributes(kind: 'instruction', status: 'pending', crm_ai_agent: ai_agent,
                                                           source_conversation: conversation, content: 'Sempre informe o prazo de entrega.')
    expect(ai_agent.reload.instructions).to eq('Seja cordial.')
  end

  it 'rates only people or only the AI when the administrator chose so' do
    ai_agent = create(:crm_ai_agent, account: account)
    conversation_with(sender: ai_agent.agent_bot)
    human = conversation_with(sender: attendant)
    setting.update!(audience: 'humans')
    allow(client).to receive(:chat).and_return(answer)

    described_class.new(account, date: date).perform

    expect(CrmAiAuditReview.pluck(:subject_id)).to eq([human.id])
  end

  it 'saves the data of a call without a transcript, with no AI call' do
    contact = create(:contact, account: account)
    inbox = create(:channel_twilio_voice, account: account).inbox
    create(:twilio_voice_call, inbox: inbox, contact: contact, status: 'missed', created_at: day)
    create(:twilio_voice_call, inbox: inbox, contact: contact, direction: 'outbound', status: 'completed',
                               duration_seconds: 90, agent: attendant, created_at: day + 10.minutes)
    allow(client).to receive(:chat)

    expect(described_class.new(account, date: date).perform).to eq(2)

    expect(client).not_to have_received(:chat)
    reviews = CrmAiAuditReview.order(:subject_id)
    expect(reviews.map(&:status)).to eq(%w[no_transcript no_transcript])
    expect(reviews.first.call_data).to include('missed' => true, 'callback' => true)
    expect(reviews.second).to have_attributes(agent_id: attendant.id, score: nil)
    expect(reviews.second.call_data).to include('direction' => 'outbound', 'duration_seconds' => 90, 'missed' => false)
  end

  it 'stops at the one limit of the Curador and continues the same day on the next run' do
    3.times { conversation_with(sender: attendant) }
    curator.update!(self_learning_daily_limit: 2)
    allow(client).to receive(:chat).and_return(answer)

    expect(described_class.new(account, date: date).perform).to eq(2)
    expect(described_class.new(account, date: date).perform).to eq(1)
    expect(described_class.new(account, date: date).perform).to eq(0)
  end

  it 'reads every conversation of the day in batches, going on from where the last batch stopped' do
    5.times { conversation_with(sender: attendant) }
    allow(client).to receive(:chat).and_return(answer)
    run = CrmAiBackgroundRun.create!(account: account, kind: 'daily_audit', status: 'running', started_at: Time.current)

    batches = Array.new(3) do
      audit = described_class.new(account, date: date)
      [audit.perform(run: run, batch: 2), audit.more?]
    end

    expect(batches).to eq([[2, true], [2, true], [1, false]])
    expect(CrmAiAuditReview.count).to eq(5)
    expect(run).to have_attributes(items_processed: 5)
  end

  it 'keeps the chosen limit across the batches of one daily run' do
    3.times { conversation_with(sender: attendant) }
    curator.update!(self_learning_daily_limit: 2)
    allow(client).to receive(:chat).and_return(answer)
    run = CrmAiBackgroundRun.create!(account: account, kind: 'daily_audit', status: 'running', started_at: Time.current)
    # The AI call of the first batch, linked to the run.
    create(:crm_ai_usage, account: account, feature: 'daily_audit', background_run_id: run.id)

    audit = described_class.new(account, date: date)

    expect(audit.perform(run: run, batch: 2)).to eq(1)
    expect([audit.more?, audit.stopped?]).to eq([false, true])
    expect(run).to have_attributes(items_processed: 1, skip_reason: nil, details: include('stopped' => 1, 'stopped_daily_limit' => 1))
  end

  describe 'in batches, with what cannot be rated' do
    let(:run) { CrmAiBackgroundRun.create!(account: account, kind: 'daily_audit', status: 'running', started_at: Time.current) }

    # The batches until the day is done, each one a new reader (as the job does), with a ceiling against a loop.
    def read_batches(size: 10, ceiling: 6)
      (1..ceiling).find do
        audit = described_class.new(account, date: date)
        audit.perform(run: run, batch: size)
        run.save!
        run.reload
        !audit.more?
      end
    end

    it 'stops at once without a main AI, as every other conversation would end the same way' do
      3.times { conversation_with(sender: attendant) }
      allow(client).to receive(:chat).and_return(Crm::Ai::Result.blocked(:provider_missing, usage: nil))

      expect(read_batches).to eq(1)
      expect(client).to have_received(:chat).once
      expect(run.skip_reason).to eq('provider_missing')
      expect(CrmAiAuditReview.count).to eq(0)
    end

    it 'tries once a marked review whose new rating fails, keeping the old one' do
      marked = conversation_with(sender: attendant)
      others = Array.new(3) { conversation_with(sender: attendant) }
      review = create(:crm_ai_audit_review, account: account, subject: marked, conversation: marked, report_date: date, status: 'rated',
                                            score: 9, reaudit_requested_at: Time.current)
      allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: 'sem json', usage: nil), answer)

      expect(read_batches(size: 2)).to eq(2)
      expect(client).to have_received(:chat).exactly(4).times
      expect(review.reload).to have_attributes(status: 'rated', score: 9, reaudit_requested_at: be_present)
      expect(CrmAiAuditReview.where(subject: others).pluck(:status)).to all(eq('rated'))
    end

    it 'stops after ten in a row without an answer, and goes on later without rating again what it rated' do
      14.times { conversation_with(sender: attendant) }
      calls = 0
      allow(client).to receive(:chat) { (calls += 1) <= 2 ? answer : Crm::Ai::Result.failure('timeout', usage: nil) }

      expect(read_batches(size: 5)).to eq(3)
      expect(calls).to eq(12)
      expect(run).to have_attributes(items_processed: 2, rated_count: 2, stopped_code: 'no_answer', skip_reason: nil)
      expect(CrmAiAuditReview.group(:status).count).to eq('rated' => 2, 'error' => 10)

      allow(client).to receive(:chat).and_return(answer)
      described_class.new(account, date: date).perform
      expect(client).to have_received(:chat).exactly(12 + 12).times
      expect(CrmAiAuditReview.group(:status).count).to eq('rated' => 14)
    end

    it 'is not a skipped run when a block stops it after some ratings' do
      3.times { conversation_with(sender: attendant) }
      allow(client).to receive(:chat).and_return(answer, answer, Crm::Ai::Result.blocked(:over_budget, usage: nil))

      expect(read_batches).to eq(1)
      expect(run).to have_attributes(items_processed: 2, skip_reason: nil, details: include('stopped_over_budget' => 1))
    end
  end

  describe 'a conversation where the customer never wrote' do
    let(:run) { CrmAiBackgroundRun.create!(account: account, kind: 'daily_audit', status: 'running', started_at: Time.current) }

    def company_only
      conversation_with(sender: attendant).tap { |conversation| conversation.messages.incoming.delete_all }
    end

    it 'is saved without a score, an AI call or an error, and takes no place of the limit or of the batch' do
      silent = Array.new(3) { company_only }
      talked = Array.new(3) { conversation_with(sender: attendant) }
      curator.update!(self_learning_daily_limit: 2)
      allow(client).to receive(:chat).and_return(answer)

      batches = Array.new(2) do
        audit = described_class.new(account, date: date)
        [audit.perform(run: run, batch: 1).tap { run.save! }, audit.more?]
      end

      expect(batches.first).to eq([1, true])
      expect(client).to have_received(:chat).twice
      expect(CrmAiAuditReview.where(subject: silent)).to all(have_attributes(status: 'no_customer', score: nil, scores: {}, agent_id: attendant.id))
      expect(CrmAiAuditReview.where(subject: talked).pluck(:status)).to eq(%w[rated rated])
      expect(run).to have_attributes(items_processed: 2, details: include('no_customer' => 3, 'conversations' => 2))
      expect(run.details).not_to include('errors')
    end

    it 'is not looked at again on the next run of the day' do
      company_only
      allow(client).to receive(:chat)

      expect(described_class.new(account, date: date).perform(run: run)).to eq(0)
      described_class.new(account, date: date).perform(run: run)

      expect(client).not_to have_received(:chat)
      expect(run).to have_attributes(items_processed: 0, skip_reason: nil, details: { 'no_customer' => 1 })
    end

    it 'counts a photo or an audio of the customer as theirs' do
      company_only.messages.create!(account: account, inbox: Conversation.last.inbox, message_type: :incoming, content: nil,
                                    content_type: :text, created_at: day, sender: Conversation.last.contact)
      Conversation.last.update_columns(status: :resolved) # rubocop:disable Rails/SkipsModelValidations
      allow(client).to receive(:chat).and_return(answer)

      expect(described_class.new(account, date: date).perform).to eq(1)
    end
  end

  describe 'an answer without a score' do
    let(:run) { CrmAiBackgroundRun.new(account: account, kind: 'daily_audit', started_at: Time.current) }

    def rate_with(content, output_tokens: 90)
      conversation_with(sender: attendant)
      usage = create(:crm_ai_usage, account: account, feature: 'daily_audit', output_tokens: output_tokens)
      allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: content, usage: usage))
      described_class.new(account, date: date).perform(run: run)
      CrmAiAuditReview.sole.status
    end

    it 'says that no criterion applies, which is not an error' do
      scores = criteria.to_h { |criterion| [criterion.id.to_s, nil] }

      expect(rate_with({ scores: scores, summary: 'Só um aviso.' }.to_json)).to eq('not_applicable')
      expect(run.details).to eq('not_applicable' => 1)
    end

    it 'counts why, without keeping any text of the answer' do
      { '{"scores": {"1": 8' => 'not_json', '{"summary": "Maria"}' => 'no_scores', '{"scores": {"0": 9}}' => 'other_scores' }
        .each do |content, reason|
          CrmAiAuditReview.delete_all
          Conversation.where(account: account).destroy_all
          run.details = {}

          expect(rate_with(content)).to eq('error')
          expect(run.details).to eq('errors' => 1, 'error_reasons' => { reason => 1 })
        end
    end

    it 'says it was cut when it used all the tokens it could' do
      expect(rate_with('{"scores": {"1": 8', output_tokens: described_class::MAX_TOKENS)).to eq('error')
      expect(run.details['error_reasons']).to eq('truncated' => 1)
    end
  end

  it 'saves an error when the answer cannot be read and stops when the account is blocked' do
    conversation_with(sender: attendant)
    conversation_with(sender: attendant)
    blocked = Crm::Ai::Result.blocked(:budget_exceeded, usage: nil)
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: 'sem json', usage: nil), blocked)

    expect(described_class.new(account, date: date).perform).to eq(1)
    expect(CrmAiAuditReview.pluck(:status)).to eq(['error'])
  end

  it 'stops at the first call the provider refuses, without a review with an error for each conversation' do
    2.times { conversation_with(sender: attendant) }
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.failure('unauthorized', usage: nil, refused: true))
    run = CrmAiBackgroundRun.new(account: account, kind: 'daily_audit', started_at: Time.current)

    expect(described_class.new(account, date: date).perform(run: run)).to eq(0)
    expect(client).to have_received(:chat).once
    expect(run).to have_attributes(stopped_code: 'unauthorized', skip_reason: nil)
    expect(CrmAiAuditReview.count).to eq(0)
  end

  it 'does not start when it is off, has no criteria or the AI is blocked' do
    conversation_with(sender: attendant)
    run = CrmAiBackgroundRun.new(account: account, kind: 'daily_audit', started_at: Time.current)
    setting.update!(enabled: false)
    described_class.new(account, date: date).perform(run: run)
    expect(run.skip_reason).to eq('audit_off')

    setting.update!(enabled: true)
    CrmAiAuditCriterion.where(account_id: account.id).update_all(active: false) # rubocop:disable Rails/SkipsModelValidations
    described_class.new(account, date: date).perform(run: run.tap { |row| row.skip_reason = nil })
    expect(run.skip_reason).to eq('no_criteria')

    CrmAiAuditCriterion.where(account_id: account.id).update_all(active: true) # rubocop:disable Rails/SkipsModelValidations
    allow(Crm::Ai::Client).to receive(:account_blocked_reason).and_return(:blocked_budget)
    described_class.new(account, date: date).perform(run: run.tap { |row| row.skip_reason = nil })
    expect(run.skip_reason).to eq('blocked_budget')
    expect(CrmAiAuditReview.count).to eq(0)
  end
end

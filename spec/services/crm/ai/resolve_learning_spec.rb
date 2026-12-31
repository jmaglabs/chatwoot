require 'rails_helper'

# Aprender with "A cada conversa resolvida". Every AI call is a stub: no provider is called.
RSpec.describe Crm::Ai::ResolveLearning do
  include ActiveJob::TestHelper

  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let(:user) { create(:user, account: account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:client) { instance_double(Crm::Ai::Client) }
  let!(:setting) do
    create(:crm_ai_setting, :active, :with_api_key, account: account, self_learning_enabled: true, self_learning_schedule: 'resolve')
  end
  let(:resolved_at) { 3.minutes.ago }
  let(:calls) { [] }
  let(:answers) { {} }

  before do
    allow(Crm::Ai::Client).to receive(:account_blocked_reason).and_return(nil)
    allow(Crm::Ai::Client).to receive(:new) do |**arguments|
      instance_double(Crm::Ai::Client).tap do |double|
        allow(double).to receive(:chat) do |**request|
          calls << request.merge(feature: arguments[:feature])
          answers.fetch(arguments[:feature]) { success('{}') }
        end
      end
    end
  end

  def success(content)
    Crm::Ai::Result.success(content: content, usage: nil)
  end

  def learned(items: [{ title: 'Trocas', content: 'Trocas em até 30 dias.' }], company: [], replies: [], **more)
    success({ items: items, company: company.map { |text| { content: text } }, replies: replies, **more }.to_json)
  end

  def verdicts(*list)
    success({ verdicts: list.each_with_index.map { |verdict, index| { id: index + 1, verdict: verdict } } }.to_json)
  end

  def say(conversation, content, type: :incoming, **)
    create(:message, conversation: conversation, account: account, inbox: conversation.inbox, message_type: type, content: content, **)
  end

  def talk(human: true, status: :resolved, **)
    conversation = create(:conversation, account: account, inbox: inbox, **)
    say(conversation, 'Vocês trocam?')
    say(conversation, 'Trocamos em até 30 dias.', type: :outgoing, sender: user) if human
    close(conversation, status)
  end

  def close(conversation, status = :resolved)
    conversation.update_columns(status: Conversation.statuses[status]) # rubocop:disable Rails/SkipsModelValidations
    conversation
  end

  def resolve(conversation, at: resolved_at)
    Crm::Ai::PendingAfterClose.new(conversation.reload, resolved_at: at).perform
  end

  def features
    calls.pluck(:feature)
  end

  def auto!
    CrmAiTeamAgent.for(account, 'curator').tap { |agent| agent.update!(autonomy: 'auto') }
  end

  describe 'when the conversation is resolved' do
    let(:pending_answer) { { situation: 'resolved', reason: 'Dúvida respondida.', next_step: '' } }

    it 'finds what is left to do and learns in one call, and waits for approval' do
      answers['self_learning'] = learned(pending: pending_answer)
      conversation = talk

      resolve(conversation)

      expect(features).to eq(['self_learning'])
      expect(calls.first[:system]).to include('"pending"', '"items"', 'is a source of facts')
      expect(calls.first[:prompt]).to include('Customer: Vocês trocam?', 'Human agent: Trocamos em até 30 dias.')
      expect(CrmKnowledgeSuggestion.sole).to have_attributes(title: 'Trocas', status: 'pending', source_conversation: conversation)
      expect(CrmKnowledgeItem.count).to eq(0)
      expect(CrmAiConversationAnalysis.find_by!(conversation_id: conversation.id)).to have_attributes(situation: 'resolved', error_code: nil)
    end

    it 'reads the whole conversation, with audios, what the team told the AI and no private notes' do
      conversation = talk
      say(conversation, 'Nota interna qualquer', type: :outgoing, sender: user, private: true)
      audio = say(conversation, '', type: :outgoing, sender: user)
      audio.attachments.create!(account_id: account.id, file_type: :audio, meta: { 'transcribed_text' => 'Frete grátis acima de 200.' },
                                file: { io: StringIO.new('a'), filename: 'a.ogg', content_type: 'audio/ogg' })
      Crm::AiAgents::Guidance.new(conversation: conversation, user: user, text: 'A loja abre aos sábados.').perform(answer: false)
      close(conversation)

      resolve(conversation)

      prompt = calls.first[:prompt]
      expect(prompt).to include('Human agent: (audio) Frete grátis acima de 200.', 'Team guidance: A loja abre aos sábados.')
      expect(prompt).not_to include('Nota interna qualquer')
    end

    it 'learns from a conversation only the AI answered when the team guided it' do
      conversation = talk(human: false)
      Crm::AiAgents::Guidance.new(conversation: conversation, user: user, text: 'A loja abre aos sábados.').perform(answer: false)
      close(conversation)

      resolve(conversation)

      expect(features).to eq(['self_learning'])
    end

    it 'does not learn without a person in it, from a group, or with another schedule, and still looks for what is left to do' do
      [talk(human: false), talk(group_chat: true)].each { |conversation| resolve(conversation) }
      expect(features).to eq(['pending_analysis'])

      %w[daily on_demand].each do |schedule|
        setting.update!(self_learning_schedule: schedule)
        calls.clear
        resolve(talk)
        expect(features).to eq(['pending_analysis'])
      end
      setting.update!(self_learning_schedule: 'resolve', self_learning_enabled: false)
      calls.clear
      resolve(talk)
      expect(features).to eq(['pending_analysis'])
    end

    it 'reads it once: resolved again without anything new costs nothing' do
      answers['self_learning'] = learned(pending: pending_answer)
      conversation = talk
      resolve(conversation)

      resolve(conversation)
      expect(calls.size).to eq(1)

      travel 1.minute do
        say(conversation, 'E o prazo?')
        close(conversation)
        resolve(conversation, at: Time.current)
      end
      expect(calls.size).to eq(2)
    end

    it 'does not suggest again what a person rejected in this conversation' do
      answers['self_learning'] = learned
      conversation = talk
      resolve(conversation)
      CrmKnowledgeSuggestion.sole.reject!(user: user)

      travel 1.minute do
        say(conversation, 'Obrigado')
        close(conversation)
        resolve(conversation, at: Time.current)
      end

      expect(CrmKnowledgeSuggestion.count).to eq(1)
    end

    it 'keeps what was found before and says why when the joint call fails' do
      answers['self_learning'] = Crm::Ai::Result.failure('rate_limited', usage: nil)
      conversation = talk

      expect(resolve(conversation).error_code).to eq('rate_limited')

      expect(CrmAiConversationAnalysis.find_by!(conversation_id: conversation.id).error_code).to eq('rate_limited')
      expect(CrmAiLearningRead.where(conversation_id: conversation.id)).to be_empty
    end

    it 'records nothing when the call is blocked' do
      answers['self_learning'] = Crm::Ai::Result.blocked(:over_budget, usage: nil)
      conversation = talk

      resolve(conversation)

      expect(CrmAiConversationAnalysis.where(conversation_id: conversation.id)).to be_empty
      expect(CrmAiLearningRead.where(conversation_id: conversation.id)).to be_empty
    end

    it 'still learns when what is left to do was already found' do
      conversation = talk
      CrmAiConversationAnalysis.create!(account: account, conversation: conversation, situation: 'resolved',
                                        last_message_id: conversation.messages.maximum(:id), analyzed_at: Time.current)

      resolve(conversation)

      expect(features).to eq(['self_learning'])
      expect(calls.first[:system]).not_to include('"pending"')
    end

    it 'stops at the limit of the card in 24 hours' do
      setting.update!(self_learning_daily_limit: 1)
      CrmAiUsage.create!(account: account, feature: 'self_learning', provider: 'openai', model: 'gpt-5', status: 'ok')

      resolve(talk)

      expect(features).to eq(['pending_analysis'])
    end

    it 'leaves the daily reading out' do
      expect(setting).to have_attributes(daily_learning?: false, resolve_learning?: true)
      talk
      expect { Crm::Ai::SelfLearningAccountJob.perform_now(account.id) }.not_to have_enqueued_job(Crm::Ai::DailyReadingJob)
    end
  end

  describe 'saving alone' do
    let(:found) { learned(company: ['Abrimos às 9h.'], replies: [{ code: 'troca', content: 'Trocamos em até 30 dias.' }]) }

    before do
      answers['self_learning'] = found
      auto!
    end

    it 'puts what changes nothing into the Cérebro, without a reviewer; respostas rápidas still wait' do
      CrmKnowledgeItem.create!(account: account, title: 'Frete', content: 'Grátis acima de R$ 200.', source: 'manual')
      answers['knowledge_check'] = verdicts('new', 'new')

      resolve(talk)

      expect(features).to eq(%w[self_learning knowledge_check])
      expect(calls.last[:prompt]).to include('1. Trocas: Trocas em até 30 dias.', '2. Abrimos às 9h.', '### Frete')
      expect(CrmKnowledgeItem.pluck(:title)).to contain_exactly('Frete', 'Trocas')
      expect(CrmCompanyMemory.pluck(:content)).to eq(['Abrimos às 9h.'])
      expect(CrmKnowledgeSuggestion.order(:id).pluck(:kind, :status, :reviewed_by_id))
        .to eq([['knowledge', 'approved', nil], ['company_memory', 'approved', nil], ['canned_response', 'pending', nil]])
    end

    it 'keeps for a person what says something else than the Cérebro, and drops what is known or of one customer' do
      answers['knowledge_check'] = verdicts('conflict', 'known')

      resolve(talk)

      expect(CrmKnowledgeItem.count).to eq(0)
      expect(CrmCompanyMemory.count).to eq(0)
      expect(CrmKnowledgeSuggestion.order(:id).pluck(:kind, :status)).to eq([%w[knowledge pending], %w[canned_response pending]])
    end

    it 'keeps everything for a person without a clear answer' do
      [success('não sei'), Crm::Ai::Result.failure('timeout', usage: nil), Crm::Ai::Result.blocked(:over_budget, usage: nil),
       success('{"verdicts":[{"id":1,"verdict":"new"},{"id":1,"verdict":"conflict"}]}')].each do |answer|
        CrmKnowledgeSuggestion.delete_all
        answers['knowledge_check'] = answer
        resolve(talk)
        expect(CrmKnowledgeSuggestion.where(status: 'pending').count).to eq(3)
      end
      expect(CrmKnowledgeItem.count).to eq(0)
    end

    it 'never saves alone a text with a phone number' do
      answers['self_learning'] = learned(items: [{ title: 'Contato', content: 'Ligue para (11) 98888-7777.' }])

      resolve(talk)

      expect(features).to eq(['self_learning'])
      expect(CrmKnowledgeSuggestion.sole).to have_attributes(status: 'pending')
    end

    it 'leaves for a person what the Cérebro cannot take' do
      stub_const('CrmKnowledgeItem::MAX_PER_ACCOUNT', 0)
      answers['knowledge_check'] = verdicts('new', 'new')

      resolve(talk)

      expect(CrmKnowledgeSuggestion.knowledge.sole).to have_attributes(status: 'pending')
      expect(CrmCompanyMemory.count).to eq(1)
    end

    it 'saves alone in the daily reading too, without counting the check in the limit' do
      setting.update!(self_learning_schedule: 'daily', self_learning_daily_limit: 5)
      answers['knowledge_check'] = verdicts('new', 'new')
      talk
      run = CrmAiBackgroundRun.create!(account: account, kind: 'self_learning', started_at: Time.current)

      expect(Crm::Ai::SelfLearning.new(account).perform(run: run)).to eq(3)
      expect(CrmKnowledgeItem.count).to eq(1)

      %w[self_learning knowledge_check].each do |feature|
        CrmAiUsage.create!(account: account, feature: feature, provider: 'openai', model: 'gpt-5', status: 'ok',
                           background_run_id: run.id)
      end
      expect(Crm::Ai::DailyLimit.new(account, run: run).left).to eq(4)
    end

    it 'never takes what an AI agent wrote as a source in the daily reading' do
      setting.update!(self_learning_schedule: 'daily')
      conversation = talk
      say(conversation, 'Entrega em 1 dia.', type: :outgoing, sender: create(:crm_ai_agent, account: account).agent_bot)

      Crm::Ai::SelfLearning.new(account).perform

      expect(calls.first[:system]).to include(Crm::Ai::SelfLearningPrompt::SOURCE_RULE)
      expect(calls.first[:prompt]).to include('Human agent: Trocamos em até 30 dias.', 'AI agent: Entrega em 1 dia.')
    end

    it 'never takes what an AI agent wrote as a source in the reading of the audit, and saves alone there' do
      setting.update!(self_learning_schedule: 'daily')
      CrmAiAuditSetting.for!(account).update!(enabled: true)
      conversation = talk
      say(conversation, 'Entrega em 1 dia.', type: :outgoing, sender: create(:crm_ai_agent, account: account).agent_bot)
      answers['daily_audit'] = learned
      answers['knowledge_check'] = verdicts('new')

      Crm::Ai::DailyAudit.new(account, date: Time.current.to_date).perform

      expect(calls.first[:system]).to include(Crm::Ai::SelfLearningPrompt::SOURCE_RULE)
      expect(calls.first[:prompt]).to include('AI agent: Entrega em 1 dia.')
      expect(CrmKnowledgeItem.pluck(:title)).to eq(['Trocas'])
    end

    it 'leaves everything pending when a person asked to rate the conversation' do
      setting.update!(self_learning_schedule: 'daily')
      CrmAiAuditSetting.for!(account).update!(enabled: true)
      conversation = talk
      answers['daily_audit'] = found

      Crm::Ai::DailyAudit.new(account, date: Time.current.to_date, only: [conversation.id]).perform

      expect(features).to eq(['daily_audit'])
      expect(CrmKnowledgeSuggestion.pluck(:status)).to eq(%w[pending pending pending])
      expect(CrmKnowledgeItem.count).to eq(0)
      expect(CrmCompanyMemory.count).to eq(0)
    end

    it 'starts the daily reading from the last day when it takes over again' do
      setting.update!(self_learning_schedule: 'daily', self_learning_checked_until: 1.month.ago)
      expect(setting.self_learning_checked_until).to be_nil

      setting.update!(self_learning_checked_until: 1.hour.ago)
      setting.update!(self_learning_daily_limit: 5)
      expect(setting.self_learning_checked_until).to be_present
    end

    it 'only suggests in a reading a person asked for' do
      conversation = talk

      outcome = Crm::Ai::SelfLearning.new(account).learn(conversation)

      expect(outcome.created).to eq(3)
      expect(features).to eq(['self_learning'])
      expect(CrmKnowledgeItem.count).to eq(0)
    end
  end
end

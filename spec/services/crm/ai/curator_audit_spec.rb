require 'rails_helper'

# The Curador e Auditor reads each conversation once for both of its parts:
# Aprender (Crm::Ai::SelfLearning) and Avaliar (Crm::Ai::DailyAudit), whichever
# reads first. Every AI call is a stub: no provider is called.
RSpec.describe 'Curador e Auditor: one reading for both parts' do # rubocop:disable RSpec/DescribeClass
  let(:account) { create(:account, locale: 'pt_BR') }
  let(:zone) { Time.find_zone('America/Sao_Paulo') }
  let(:day) { Date.new(2026, 12, 16) }
  let(:now) { zone.local(2026, 12, 17, 7, 10) }
  let(:client) { instance_double(Crm::Ai::Client) }
  let(:attendant) { create(:user, account: account, role: :agent) }
  let!(:settings) { create(:crm_ai_setting, :active, account: account, self_learning_enabled: true) }
  let!(:audit) { CrmAiAuditSetting.for!(account).tap { |row| row.update!(enabled: true) } }
  let(:criteria) { CrmAiAuditCriterion.where(account_id: account.id).ordered.to_a }

  before do
    allow(Crm::Ai::Client).to receive_messages(new: client, account_blocked_reason: nil)
  end

  # The flat JSON of both parts: one article to learn and the rating.
  def answer
    scores = { criteria[0].id.to_s => 8, criteria[1].id.to_s => 6, criteria[2].id.to_s => true, criteria[3].id.to_s => nil,
               criteria[4].id.to_s => false }
    Crm::Ai::Result.success(content: { items: [{ title: 'Trocas', content: 'Até 30 dias com a nota fiscal.' }], company: [],
                                       memories: [], scores: scores, summary: 'Atendimento educado.',
                                       improvement: 'Diga o próximo passo.', excerpt: 'Trocamos em até 30 dias.', rule: nil }.to_json,
                            usage: nil)
  end

  # A resolved conversation answered by a person on the day.
  def answered_conversation
    conversation = create(:conversation, account: account)
    at = zone.local(day.year, day.month, day.day, 14)
    create(:message, conversation: conversation, account: account, inbox: conversation.inbox, content: '[TESTE] Vocês trocam?',
                     created_at: at)
    create(:message, conversation: conversation, account: account, inbox: conversation.inbox, message_type: :outgoing,
                     sender: attendant, content: '[TESTE] Trocamos em até 30 dias.', created_at: at + 1.minute)
    conversation.update_columns(status: Conversation.statuses[:resolved], updated_at: now - 2.hours) # rubocop:disable Rails/SkipsModelValidations
    conversation
  end

  it 'rates in the same call when the Curador reads first, and the audit does not read it again' do
    conversation = answered_conversation
    allow(client).to receive(:chat).and_return(answer)

    expect(Crm::Ai::SelfLearning.new(account, now: now).perform).to eq(1)

    expect(client).to have_received(:chat).once
    expect(client).to have_received(:chat).with(hash_including(system: include('# Job 1: knowledge', '"replies"', '# Job 2: audit'),
                                                               prompt: include('Human agent: [TESTE] Trocamos'),
                                                               max_tokens: Crm::Ai::CuratorAuditPrompt::MAX_TOKENS))
    expect(CrmKnowledgeSuggestion.sole).to have_attributes(title: 'Trocas', status: 'pending', source_conversation: conversation)
    expect(CrmAiAuditReview.sole).to have_attributes(subject: conversation, report_date: day, status: 'rated', handled_by: 'human',
                                                     agent_id: attendant.id)

    expect(Crm::Ai::DailyAudit.new(account, date: day, now: now).perform).to eq(0)
    expect(client).to have_received(:chat).once
  end

  it 'learns in the same call when the audit reads first, and the Curador does not read it again' do
    conversation = answered_conversation
    allow(client).to receive(:chat).and_return(answer)
    run = CrmAiBackgroundRun.new(account: account, kind: 'daily_audit', started_at: now)

    expect(Crm::Ai::DailyAudit.new(account, date: day, now: now).perform(run: run)).to eq(1)

    expect(client).to have_received(:chat).with(hash_including(system: include('# Job 1: knowledge', '# Job 2: audit'))).once
    expect(CrmAiAuditReview.sole).to have_attributes(subject: conversation, status: 'rated')
    expect(CrmKnowledgeSuggestion.sole).to have_attributes(title: 'Trocas', status: 'pending', source_conversation: conversation)
    expect(run.items_created).to eq(1)

    expect(Crm::Ai::SelfLearning.new(account, now: now).perform).to eq(0)
    expect(client).to have_received(:chat).once
  end

  it 'only learns when Avaliar is off or has no criteria' do
    answered_conversation
    audit.update!(enabled: false)
    allow(client).to receive(:chat).and_return(answer)

    Crm::Ai::SelfLearning.new(account, now: now).perform

    expect(client).to have_received(:chat).with(hash_including(system: satisfy { |text| text.exclude?('# Job 2') },
                                                               prompt: include('Agent: [TESTE] Trocamos'),
                                                               max_tokens: Crm::Ai::SelfLearning::MAX_TOKENS))
    expect(CrmAiAuditReview.count).to eq(0)
  end

  it 'only rates when Aprender is off or reads only on demand' do
    answered_conversation
    settings.update!(self_learning_schedule: 'on_demand')
    allow(client).to receive(:chat).and_return(answer)

    expect(Crm::Ai::DailyAudit.new(account, date: day, now: now).perform).to eq(1)

    expect(client).to have_received(:chat).with(hash_including(system: satisfy { |text| text.exclude?('# Job 1') },
                                                               max_tokens: Crm::Ai::DailyAudit::MAX_TOKENS))
    expect(CrmKnowledgeSuggestion.count).to eq(0)
    expect(CrmAiLearningRead.count).to eq(0)
  end

  it 'leaves today to the daily audit and follows its inboxes' do
    conversation = answered_conversation
    other_inbox = create(:inbox, account: account)
    audit.update!(inbox_ids: [other_inbox.id])
    allow(client).to receive(:chat).and_return(answer)

    Crm::Ai::SelfLearning.new(account, now: now).perform

    expect(client).to have_received(:chat).with(hash_including(system: satisfy { |text| text.exclude?('# Job 2') }))
    expect(CrmAiAuditReview.count).to eq(0)
    expect(Crm::Ai::AuditPart.new(account, now: now).for(conversation)).to be_nil
  end

  it 'rates only a day before today, leaving today to the daily audit' do
    conversation = answered_conversation
    later = now + 1.day
    allow(client).to receive(:chat).and_return(answer)
    conversation.messages.update_all(created_at: later - 1.hour) # rubocop:disable Rails/SkipsModelValidations

    expect(Crm::Ai::AuditPart.new(account, now: later).for(conversation)).to be_nil
    expect(Crm::Ai::AuditPart.new(account, now: later + 1.day).for(conversation)).to have_attributes(date: later.to_date)
  end

  it 'adds the instructions of each part to its own job' do
    answered_conversation
    CrmAiTeamAgent.for(account, CrmAiTeamAgent::CURATOR).update!(custom_instructions: 'Aprenda os preços.')
    CrmAiTeamAgent.for(account, CrmAiTeamAgent::AUDITOR).update!(custom_instructions: 'Cite o protocolo.')
    allow(client).to receive(:chat).and_return(answer)

    Crm::Ai::SelfLearning.new(account, now: now).perform

    expect(client).to have_received(:chat) do |options|
      learn, rate = options[:system].split('# Job 2: audit')
      expect(learn).to include('Aprenda os preços.')
      expect(rate).to include('Cite o protocolo.')
    end
  end
end

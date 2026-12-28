require 'rails_helper'

RSpec.describe Crm::Ai::SelfLearning do
  let(:account) { create(:account) }
  let(:now) { Time.zone.parse('2026-12-17 07:10:00') }
  let(:client) { instance_double(Crm::Ai::Client) }
  let!(:setting) { create(:crm_ai_setting, :active, account: account, self_learning_enabled: true) }

  def answer(*items, memories: [], company: [], replies: [])
    texts = { company: company, memories: memories }.transform_values { |list| list.map { |text| { content: text } } }
    Crm::Ai::Result.success(content: { items: items, **texts, replies: replies }.to_json, usage: nil)
  end

  def resolved_conversation(at: now - 2.hours, human_reply: true)
    conversation = create(:conversation, account: account)
    create(:message, conversation: conversation, account: account, inbox: conversation.inbox, content: 'Vocês trocam?')
    if human_reply
      create(:message, conversation: conversation, account: account, inbox: conversation.inbox, message_type: :outgoing,
                       content: 'Trocamos em até 30 dias com a nota.')
    end
    conversation.update_columns(status: Conversation.statuses[:resolved], updated_at: at) # rubocop:disable Rails/SkipsModelValidations
    conversation
  end

  before do
    allow(Crm::Ai::Client).to receive_messages(new: client, account_blocked_reason: nil)
  end

  it 'turns what an agent taught into pending suggestions, never into knowledge' do
    conversation = resolved_conversation
    allow(client).to receive(:chat).and_return(answer({ title: 'Trocas', content: 'Até 30 dias com a nota fiscal.' }))

    expect(described_class.new(account, now: now).perform).to eq(1)

    expect(CrmKnowledgeSuggestion.last).to have_attributes(title: 'Trocas', status: 'pending', source_conversation: conversation)
    expect(CrmKnowledgeItem.count).to eq(0)
    expect(Crm::Ai::Client).to have_received(:new).with(account: account, feature: 'self_learning', source: nil, conversation: conversation,
                                                        provider: an_instance_of(Crm::Ai::AccountProvider))
    expect(setting.reload.self_learning_checked_until).to eq(now)
  end

  it 'gives its background run the conversations read and the suggestions of each kind' do
    resolved_conversation
    resolved_conversation(at: now - 1.hour)
    allow(client).to receive(:chat).and_return(
      answer({ title: 'Trocas', content: 'Até 30 dias com a nota fiscal.' }, company: ['Abrimos às 9h.']),
      answer
    )
    run = CrmAiBackgroundRun.new(account: account, kind: 'self_learning', started_at: now)

    expect(described_class.new(account, now: now).perform(run: run)).to eq(2)
    expect(run).to have_attributes(items_processed: 2, items_created: 2, details: { 'knowledge' => 1, 'company_memory' => 1 })
  end

  it 'tells its background run why it did not start' do
    setting.update!(self_learning_enabled: false)
    run = CrmAiBackgroundRun.new(account: account, kind: 'self_learning', started_at: now)

    described_class.new(account, now: now).perform(run: run)

    expect(run.skip_reason).to eq('off')
  end

  it 'does nothing while self-learning is off' do
    setting.update!(self_learning_enabled: false)
    resolved_conversation
    allow(client).to receive(:chat)

    expect(described_class.new(account, now: now).perform).to eq(0)
    expect(client).not_to have_received(:chat)
  end

  it 'reads the conversations of the day with a reply written by a person, open or resolved, once' do
    resolved_conversation(human_reply: false)
    open_conversation = resolved_conversation
    open_conversation.update_columns(status: Conversation.statuses[:open]) # rubocop:disable Rails/SkipsModelValidations
    done = resolved_conversation
    create(:crm_knowledge_suggestion, account: account, source_conversation: done)
    allow(client).to receive(:chat).and_return(answer)

    described_class.new(account, now: now).perform
    described_class.new(account, now: now + 1.minute).perform

    expect(client).to have_received(:chat).once
    expect(Crm::Ai::Client).to have_received(:new).with(account: account, feature: 'self_learning', source: nil, conversation: open_conversation,
                                                        provider: an_instance_of(Crm::Ai::AccountProvider))
  end

  it 'reads all the conversations of the day in batches when there is no daily limit' do
    setting.update!(self_learning_daily_limit: nil)
    conversations = Array.new(5) { |index| resolved_conversation(at: now - (5 - index).minutes) }
    allow(client).to receive(:chat).and_return(answer)
    run = CrmAiBackgroundRun.create!(account: account, kind: 'self_learning', status: 'running', started_at: now)

    rounds = 0
    loop do
      rounds += 1
      reader = described_class.new(account, now: now)
      reader.perform(run: run, batch: 2)
      break unless reader.more?
    end

    expect(rounds).to eq(3)
    expect(run.items_processed).to eq(5)
    expect(CrmAiLearningRead.where(conversation_id: conversations.map(&:id)).count).to eq(5)
    expect(setting.reload.self_learning_checked_until).to eq(now)
  end

  it 'stops a run at the daily limit chosen, counting the batches already read' do
    setting.update!(self_learning_daily_limit: 3)
    Array.new(5) { |index| resolved_conversation(at: now - (5 - index).minutes) }
    allow(client).to receive(:chat).and_return(answer)
    run = CrmAiBackgroundRun.create!(account: account, kind: 'self_learning', status: 'running', started_at: now)

    first = described_class.new(account, now: now)
    first.perform(run: run, batch: 2)
    second = described_class.new(account, now: now)
    second.perform(run: run, batch: 2)

    expect([first.more?, second.more?]).to eq([true, false])
    expect(run.items_processed).to eq(3)
    expect(run.details).to include('stopped_daily_limit' => 1)
    expect(client).to have_received(:chat).exactly(3).times
  end

  it 'does not say it stopped when the daily limit was enough for the day' do
    setting.update!(self_learning_daily_limit: 2)
    2.times { |index| resolved_conversation(at: now - (index + 1).minutes) }
    allow(client).to receive(:chat).and_return(answer)
    run = CrmAiBackgroundRun.create!(account: account, kind: 'self_learning', status: 'running', started_at: now)

    described_class.new(account, now: now).perform(run: run, batch: 10)

    expect(run).to have_attributes(items_processed: 2, details: {})
  end

  it 'does not loop on a batch whose conversations all failed' do
    setting.update!(self_learning_daily_limit: nil)
    Array.new(2) { resolved_conversation(at: now - 3.hours) }
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.failure('provider_error', usage: nil))
    run = CrmAiBackgroundRun.create!(account: account, kind: 'self_learning', status: 'running', started_at: now)
    setting.update!(self_learning_checked_until: now - 3.hours)

    reader = described_class.new(account, now: now)
    reader.perform(run: run, batch: 2)

    expect(reader).not_to be_more
  end

  describe 'when no AI of the account answers' do
    let(:run) { CrmAiBackgroundRun.create!(account: account, kind: 'self_learning', status: 'running', started_at: now) }
    let(:failure) { Crm::Ai::Result.failure('timeout', usage: nil) }
    let(:read_ids) { [] }

    before do
      setting.update!(self_learning_daily_limit: nil)
      ids = read_ids
      allow(Crm::Ai::Client).to receive(:new) do |conversation:, **|
        ids << conversation.id
        client
      end
    end

    # The batches of a run, each with a new reader, as the job does; a ceiling against a loop.
    def read_in_batches(run, at: now)
      (1..8).find do
        reader = described_class.new(account, now: at)
        reader.perform(run: run, batch: 4)
        run.save!
        run.reload
        !reader.more?
      end
    end

    it 'stops after ten in a row, and the next run reads only what was left' do
      conversations = Array.new(16) { |index| resolved_conversation(at: now - 5.hours + index.minutes) }
      allow(client).to receive(:chat) { read_ids.size <= 2 ? answer : failure }

      expect(read_in_batches(run)).to eq(3)

      expect(read_ids).to eq(conversations.first(12).map(&:id))
      expect(run).to have_attributes(items_processed: 2, stopped_code: 'no_answer', skip_reason: nil, details: include('failed' => 10))

      read_ids.clear
      allow(client).to receive(:chat).and_return(answer)
      other = CrmAiBackgroundRun.create!(account: account, kind: 'self_learning', status: 'running', started_at: now + 1.day)
      read_in_batches(other, at: now + 1.day)

      expect(read_ids).to eq(conversations.drop(2).map(&:id))
      expect(other).to have_attributes(items_processed: 14, stopped_code: nil)
    end

    it 'goes on when only some fail, and counts them apart from the ones read' do
      8.times { |index| resolved_conversation(at: now - 5.hours + index.minutes) }
      allow(client).to receive(:chat) { [2, 3, 6].include?(read_ids.size) ? failure : answer }

      read_in_batches(run)

      expect(read_ids.uniq.size).to eq(8)
      expect(read_ids.size).to eq(8)
      expect(run).to have_attributes(items_processed: 5, stopped_code: nil, details: include('failed' => 3))
      expect(setting.reload.self_learning_checked_until).to eq(now)
    end

    it 'leaves for the next run the last ones of the day it could not read' do
      conversations = Array.new(5) { |index| resolved_conversation(at: now - 5.hours + index.minutes) }
      allow(client).to receive(:chat) { read_ids.size <= 3 ? answer : failure }

      read_in_batches(run)

      expect(read_ids.size).to eq(5)
      expect(setting.reload.self_learning_checked_until).to be < conversations[3].updated_at
      expect(run.stopped_code).to be_nil
    end

    # Each call is recorded as the client does: the limit counts it.
    def count_calls(run)
      allow(client).to receive(:chat) do
        create(:crm_ai_usage, account: account, feature: 'self_learning', background_run_id: run.id)
        yield
      end
    end

    { 5 => 0, 8 => 3 }.each do |limit, answered|
      it "leaves the ones without an answer for the next run when a daily limit of #{limit} comes first" do
        setting.update!(self_learning_daily_limit: limit)
        conversations = Array.new(10) { |index| resolved_conversation(at: now - 5.hours + index.minutes) }
        count_calls(run) { read_ids.size <= answered ? answer : failure }
        read_in_batches(run)

        expect(read_ids).to eq(conversations.first(limit).map(&:id))
        expect(run.details).to include('stopped_daily_limit' => 1, 'failed' => limit - answered)

        read_ids.clear
        setting.reload.update!(self_learning_daily_limit: nil)
        allow(client).to receive(:chat).and_return(answer)
        other = CrmAiBackgroundRun.create!(account: account, kind: 'self_learning', status: 'running', started_at: now + 1.day)
        read_in_batches(other, at: now + 1.day)
        expect(read_ids).to eq(conversations.drop(answered).map(&:id))
      end
    end

    it 'leaves them too when the tries of the reserves used up the limit between two batches' do
      conversations = Array.new(6) { |index| resolved_conversation(at: now - 5.hours + index.minutes) }
      setting.update!(self_learning_daily_limit: 6)
      count_calls(run) do
        create(:crm_ai_usage, account: account, feature: 'self_learning', background_run_id: run.id) if read_ids.size > 2
        read_ids.size <= 2 ? answer : failure
      end
      read_in_batches(run)

      expect(read_ids).to eq(conversations.first(4).map(&:id))
      expect(setting.reload.self_learning_checked_until).to eq(conversations[2].reload.updated_at - 1.second)
      expect(run.details).to include('stopped_daily_limit' => 1)
    end
  end

  it 'never reads a WhatsApp group' do
    resolved_conversation.update_columns(group_chat: true) # rubocop:disable Rails/SkipsModelValidations
    allow(client).to receive(:chat)

    described_class.new(account, now: now).perform

    expect(client).not_to have_received(:chat)
  end

  it 'drops personal data, duplicates and answers that are not JSON' do
    create(:crm_knowledge_item, account: account, title: 'Horário')
    resolved_conversation
    resolved_conversation(at: now - 1.hour)
    allow(client).to receive(:chat).and_return(
      answer({ title: 'horário', content: 'Das 9h às 18h.' }, { title: 'Contato', content: 'Escreva para ana@cliente.com' },
             { title: 'Reembolso', content: 'CPF 123.456.789-09 recebe em 5 dias.' }, { title: '', content: 'Sem título' }),
      Crm::Ai::Result.success(content: 'Não achei nada.', usage: nil)
    )

    expect(described_class.new(account, now: now).perform).to eq(0)
    expect(CrmKnowledgeSuggestion.count).to eq(0)
  end

  it 'stops when the budget runs out and starts there next time' do
    resolved_conversation(at: now - 3.hours)
    blocked_at = now - 1.hour
    resolved_conversation(at: blocked_at)
    allow(client).to receive(:chat).and_return(answer({ title: 'Trocas', content: 'Até 30 dias.' }),
                                               Crm::Ai::Result.blocked(:over_budget, usage: nil))

    expect(described_class.new(account, now: now).perform).to eq(1)
    expect(setting.reload.self_learning_checked_until).to be < blocked_at
  end

  it 'stops at the first call the provider refuses and starts there next time' do
    first = resolved_conversation(at: now - 3.hours)
    resolved_conversation(at: now - 1.hour)
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.failure('unauthorized', usage: nil, refused: true))
    run = CrmAiBackgroundRun.new(account: account, kind: 'self_learning', started_at: now)

    described_class.new(account, now: now).perform(run: run)

    expect(client).to have_received(:chat).once
    expect(run).to have_attributes(items_processed: 0, skip_reason: nil, stopped_code: 'unauthorized')
    expect(setting.reload.self_learning_checked_until).to be < first.updated_at
  end

  it 'stops at once when the main AI is gone, and reads them all in the next run' do
    first = resolved_conversation(at: now - 3.hours)
    resolved_conversation(at: now - 1.hour)
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.blocked(:provider_missing, usage: nil))
    run = CrmAiBackgroundRun.new(account: account, kind: 'self_learning', started_at: now)

    expect(described_class.new(account, now: now).perform(run: run)).to eq(0)
    expect(client).to have_received(:chat).once
    expect(run.skip_reason).to eq('provider_missing')
    expect(setting.reload.self_learning_checked_until).to be < first.updated_at
  end

  it 'does nothing while no AI of the account can run' do
    resolved_conversation
    allow(Crm::Ai::Client).to receive(:account_blocked_reason).and_return(:provider_missing)
    allow(client).to receive(:chat)

    expect(described_class.new(account, now: now).perform).to eq(0)
    expect(client).not_to have_received(:chat)
    expect(setting.reload.self_learning_checked_until).to be_nil
  end

  it 'reads the whole day whatever the number of suggestions waiting' do
    create_list(:crm_knowledge_suggestion, 51, account: account)
    2.times { |index| resolved_conversation(at: now - (index + 1).hours) }
    allow(client).to receive(:chat).and_return(answer({ title: 'Trocas', content: 'Até 30 dias.' }), answer)

    expect(described_class.new(account, now: now).perform).to eq(1)
    expect(client).to have_received(:chat).twice
    expect(CrmKnowledgeSuggestion.pending.count).to eq(52)
    expect(setting.reload.self_learning_checked_until).to eq(now)
  end

  it 'keeps in its run why it stopped in the middle, and goes on from the same conversation' do
    resolved_conversation(at: now - 3.hours)
    waiting = resolved_conversation(at: now - 1.hour)
    allow(client).to receive(:chat).and_return(answer, Crm::Ai::Result.blocked(:over_budget, usage: nil))
    run = CrmAiBackgroundRun.new(account: account, kind: 'self_learning', started_at: now)

    described_class.new(account, now: now).perform(run: run)

    expect(run).to have_attributes(items_processed: 1, skip_reason: nil, details: { 'stopped' => 1, 'stopped_over_budget' => 1 })
    expect(setting.reload.self_learning_checked_until).to be < waiting.updated_at
  end

  it 'checks repeated titles against the whole knowledge base' do
    stub_const("#{described_class}::KNOWN_TITLES", 1)
    create(:crm_knowledge_item, account: account, title: 'Trocas')
    create(:crm_knowledge_item, account: account, title: 'Frete')
    resolved_conversation
    allow(client).to receive(:chat).and_return(answer({ title: 'TROCAS', content: 'Até 30 dias.' }))

    expect(described_class.new(account, now: now).perform).to eq(0)
  end

  it 'never asks for notes about the contact nor saves the ones that come in the answer' do
    conversation = resolved_conversation
    create(:crm_contact_memory, account: account, contact: conversation.contact, content: 'Cliente desde 2022.')
    call = nil
    allow(client).to receive(:chat) do |**args|
      call = args
      answer({ title: 'Trocas', content: 'Até 30 dias.' }, memories: ['Prefere falar depois das 18h.'])
    end

    expect(described_class.new(account, now: now).perform).to eq(1)

    expect(CrmKnowledgeSuggestion.pluck(:kind)).to eq(['knowledge'])
    expect(CrmContactMemory.count).to eq(1)
    expect(call[:system]).not_to match(/memories|about this customer that|Cliente desde 2022/)
  end

  it 'suggests one fact of the company memory, never saved alone' do
    conversation = resolved_conversation
    create(:crm_company_memory, account: account, content: 'Rua das Flores, 10.')
    call = nil
    allow(client).to receive(:chat) do |**args|
      call = args
      answer(company: ['Atendemos das 9h às 18h.', 'Fale de você.'])
    end

    expect(described_class.new(account, now: now).perform).to eq(1)

    expect(CrmKnowledgeSuggestion.last).to have_attributes(kind: 'company_memory', content: 'Atendemos das 9h às 18h.', status: 'pending',
                                                           title: nil, source_conversation: conversation)
    expect(CrmCompanyMemory.count).to eq(1)
    expect(call[:system]).to include("## Already in the company memory\n- Rua das Flores, 10.")
  end

  it 'drops facts of the company already known, waiting, with personal data or without room' do
    create(:crm_company_memory, account: account, content: 'Rua das Flores, 10.')
    create(:crm_knowledge_suggestion, :company_memory, account: account, content: 'Fale de você.')
    ['rua das flores, 10.', 'fale de você.', 'Escreva para ana@cliente.com'].each do |fact|
      allow(client).to receive(:chat).and_return(answer(company: [fact]))
      resolved_conversation
      expect(described_class.new(account, now: now).perform).to eq(0)
      setting.update!(self_learning_checked_until: nil)
    end

    stub_const('CrmCompanyMemory::MAX_PER_ACCOUNT', 2)
    allow(client).to receive(:chat).and_return(answer(company: ['Atendemos das 9h às 18h.']))
    expect(described_class.new(account, now: now).perform).to eq(0)
  end

  it 'suggests one resposta rápida, never saved alone, with a clean shortcut' do
    conversation = resolved_conversation
    create(:canned_response, account: account, short_code: 'pix', content: 'Nossa chave é o CNPJ.')
    call = nil
    allow(client).to receive(:chat) do |**args|
      call = args
      answer(replies: [{ code: '/Horário de Funcionamento', content: 'Atendemos das 9h às 18h.' }, { code: 'outra', content: 'Texto.' }])
    end
    run = CrmAiBackgroundRun.new(account: account, kind: 'self_learning', started_at: now)

    expect(described_class.new(account, now: now).perform(run: run)).to eq(1)

    expect(CrmKnowledgeSuggestion.last).to have_attributes(kind: 'canned_response', title: 'horario_de_funcionamento', status: 'pending',
                                                           content: 'Atendemos das 9h às 18h.', source_conversation: conversation)
    expect(CannedResponse.count).to eq(1)
    expect(run.details).to eq('canned_response' => 1)
    expect(call[:system]).to include("## Already canned responses (shortcuts)\n- pix")
    expect(call[:system]).to include('"replies"')
  end

  it 'drops respostas rápidas already made, waiting, with personal data or too short a shortcut' do
    create(:canned_response, account: account, short_code: 'Pix', content: 'Nossa chave é o CNPJ.')
    create(:crm_knowledge_suggestion, :canned_response, account: account, title: 'horario')
    [{ code: 'pix', content: 'Outro texto.' }, { code: 'novo', content: 'Nossa chave é o CNPJ.' }, { code: 'HORARIO', content: 'Das 9h.' },
     { code: 'contato', content: 'Fale com ana@cliente.com' }, { code: 'whats', content: 'Chame no 11987654321.' },
     { code: '/', content: 'Sem atalho.' }].each do |reply|
      allow(client).to receive(:chat).and_return(answer(replies: [reply]))
      resolved_conversation
      expect(described_class.new(account, now: now).perform).to eq(0), reply.inspect
      setting.update!(self_learning_checked_until: nil)
    end
  end

  it 'drops phone numbers in company facts but keeps amounts and dates' do
    phones = ['Ligar no 11987654321.', 'Fixo 3333-4444.', 'WhatsApp 98765 4321.', 'Fala no +1 415 555 0100.']
    kept = ['Orçamento de R$ 1.500.000 aprovado.', 'Volta a falar em 17/12/2026.', 'Pediu 10.000 unidades em 2026-12-17.']
    resolved_conversation
    allow(client).to receive(:chat).and_return(answer(company: phones + kept))
    stub_const('Crm::Ai::SelfLearningTeam::MAX_FACTS', 10)

    described_class.new(account, now: now).perform

    expect(CrmKnowledgeSuggestion.company_memories.pluck(:content)).to match_array(kept)
  end

  it 'still reads a conversation that only gave an instruction suggestion and ignores their titles' do
    conversation = resolved_conversation
    create(:crm_knowledge_suggestion, :instruction, account: account, title: 'Trocas', source_conversation: conversation)
    create(:crm_knowledge_suggestion, :contact_memory, account: account)
    allow(client).to receive(:chat).and_return(answer({ title: 'Trocas', content: 'Até 30 dias com a nota fiscal.' }))

    expect(described_class.new(account, now: now).perform).to eq(1)
    expect(CrmKnowledgeSuggestion.knowledge.last).to have_attributes(title: 'Trocas', source_conversation: conversation)
  end

  describe 'the pace chosen on the card of the Curador' do
    before { allow(client).to receive(:chat).and_return(answer) }

    it 'reads at most the daily limit and remembers each conversation read' do
      setting.update!(self_learning_daily_limit: 1)
      first = resolved_conversation(at: now - 3.hours)
      resolved_conversation(at: now - 2.hours)

      described_class.new(account, now: now).perform

      expect(client).to have_received(:chat).once
      expect(CrmAiLearningRead.pluck(:conversation_id)).to eq([first.id])
      expect(CrmAiLearningRead.last.last_message_id).to eq(first.messages.maximum(:id))
    end

    it 'does not read by itself when only on demand' do
      setting.update!(self_learning_schedule: 'on_demand')
      resolved_conversation
      run = CrmAiBackgroundRun.new(account: account, kind: 'self_learning', started_at: now)

      described_class.new(account, now: now).perform(run: run)

      expect(client).not_to have_received(:chat)
      expect(run.skip_reason).to eq('off')
    end

    it 'leaves replies imported from another system to a reading asked for' do
      conversation = resolved_conversation(human_reply: false)
      reply = build(:message, conversation: conversation, account: account, inbox: conversation.inbox, message_type: :outgoing,
                              content: '[TESTE] Trocamos em até 30 dias.', additional_attributes: { 'import' => { 'source' => 'teste' } })
      reply.sender = nil
      reply.save!
      conversation.update_columns(updated_at: now - 1.hour) # rubocop:disable Rails/SkipsModelValidations

      described_class.new(account, now: now).perform

      expect(client).not_to have_received(:chat)
      expect(Crm::Ai::SelfLearningTargets.new(account)).to include(conversation.id)
    end
  end
end

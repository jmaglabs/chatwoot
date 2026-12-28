require 'rails_helper'

# A period a person asked for, read in batches by Crm::Ai::DailyReadingJob. The AI is a stub.
RSpec.describe Crm::Ai::SelfLearningPeriod do
  include ActiveJob::TestHelper

  let(:account) { create(:account, locale: 'pt_BR') }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:inbox) { create(:inbox, account: account) }
  let(:client) { instance_double(Crm::Ai::Client) }
  let(:job) { Crm::Ai::DailyReadingJob }
  let(:thread) { CrmAiTeamThread.create!(account: account, user: admin) }
  let!(:setting) { create(:crm_ai_setting, :active, account: account, self_learning_enabled: true) }

  def answer(*items)
    Crm::Ai::Result.success(content: { items: items, company: [] }.to_json, usage: nil)
  end

  # An answer of the AI that costs cents, linked to the run as Crm::Ai::Client does.
  def answers_costing(cents)
    allow(client).to receive(:chat) do
      create(:crm_ai_usage, account: account, feature: 'self_learning', cost_cents: cents, background_run_id: CrmAiBackgroundRun.current_id)
      answer
    end
  end

  # The provider refuses the call (nothing is charged), linked to the run as Crm::Ai::Client does.
  def refusal(code = 'unauthorized')
    create(:crm_ai_usage, account: account, feature: 'self_learning', status: 'error', error_code: code, cost_cents: 0,
                          background_run_id: CrmAiBackgroundRun.current_id)
    Crm::Ai::Result.failure(code, usage: nil, refused: true)
  end

  def ask(range: 30.days.ago..Time.current, **)
    run = Crm::Ai::SelfLearningRequest.start!(account, Crm::Ai::SelfLearningTargets.new(account, range: range, **), user: admin)
    thread.messages.create!(account_id: account.id, role: 'assistant', agent_kind: 'curator', content: 'Comecei',
                            actions: [{ type: 'learning_run', run_id: run.id, state: 'running', label: 'Lendo' }])
    run
  end

  # The batches one after the other, as Sidekiq would.
  def read_all(run)
    10.times do
      break if run.reload.status != 'running'

      job.perform_now(run.id, run.details['chain'])
    end
    run.reload
  end

  def reports
    thread.messages.where(agent_kind: 'curator').where.not(content: 'Comecei')
  end

  def read_ids
    CrmAiLearningRead.where(conversation_id: account.conversations.select(:id)).pluck(:conversation_id)
  end

  before do
    allow(Crm::Ai::Client).to receive_messages(new: client, account_blocked_reason: nil)
    allow(client).to receive(:chat).and_return(answer)
  end

  it 'stops after many in a row without an answer, counts them and says so in the Central' do
    16.times { |index| learning_conversation(account, at: 1.day.ago + index.minutes, inbox: inbox) }
    calls = 0
    allow(client).to receive(:chat) { (calls += 1) <= 3 ? answer : Crm::Ai::Result.failure('timeout', usage: nil) }

    run = read_all(ask)

    expect(calls).to eq(13)
    expect(run).to have_attributes(status: 'ok', items_processed: 3, stopped_code: 'no_answer')
    expect(run.details).to include('failed' => 10, 'skipped' => 10)
    expect(reports.sole.content).to include('Parei antes do fim: a IA não respondeu em 10 conversas seguidas.')

    # A new request reads what was left, never what was read.
    allow(client).to receive(:chat).and_return(answer)
    expect(read_all(ask).items_processed).to eq(13)
  end

  it 'queues one reading at a time, with what the person asked and the ceiling of the cost' do
    allow(Crm::Ai::Pricing).to receive(:cost_cents).and_return(0.5)
    2.times { learning_conversation(account, at: 1.day.ago, inbox: inbox) }
    run = nil
    expect { run = ask(inbox_id: inbox.id) }.to have_enqueued_job(job).with(kind_of(Integer), 1)

    expect(run).to have_attributes(kind: 'self_learning', status: 'running')
    expect(run.details).to include('on_demand' => 1, 'requested' => 2, 'user_id' => admin.id, 'inbox_id' => inbox.id,
                                   'estimated_cents' => 1.0, 'cap_cents' => 1.3)
    expect(Crm::Ai::SelfLearningRequest.latest(account)).to eq(run)
    expect(job.running?(account, 'self_learning')).to be(false) # not the daily round
    expect { ask }.to raise_error(Crm::Ai::SelfLearningRequest::Busy)
  end

  it 'reads the whole period in batches, the newest first' do
    stub_const("#{job}::BATCH", 2)
    old = Array.new(4) { |index| learning_conversation(account, at: (index + 2).days.ago, inbox: inbox) }
    recent = learning_conversation(account, at: 1.hour.ago, inbox: inbox)
    learning_conversation(account, at: 40.days.ago, inbox: inbox)
    allow(client).to receive(:chat).and_return(answer({ title: '[TESTE] Trocas', content: 'Até 30 dias com a nota.' }), answer)
    run = ask

    expect { job.perform_now(run.id, 1) }.to have_enqueued_job(job).with(run.id, 1)
    expect(run.reload).to have_attributes(status: 'running', items_processed: 2)
    read_all(run)

    expect(run).to have_attributes(status: 'ok', items_processed: 5, items_created: 1)
    expect(CrmKnowledgeSuggestion.last.source_conversation).to eq(recent)
    expect(read_ids).to match_array(old.map(&:id) + [recent.id])
  end

  it 'answers in the Central once' do
    5.times { |index| learning_conversation(account, at: (index + 1).hours.ago, inbox: inbox) }
    allow(client).to receive(:chat).and_return(answer({ title: '[TESTE] Trocas', content: 'Até 30 dias com a nota.' }), answer)
    run = read_all(ask)

    expect(reports.sole.content).to include('Pronto: li 5 conversas e criei 1 sugestão')
    expect(thread.messages.find_by(content: 'Comecei').actions.first['state']).to eq('done')
    expect { Crm::AiTeam::Curator::Report.new(run).deliver }.not_to change(reports, :count)
    expect(Crm::Ai::SelfLearningRequest.run_json(run)).to include(status: 'ok', read: 5, created: 1, requested: 5, stopped: nil)
  end

  it 'reads at most what the person confirmed, also when more conversations arrive meanwhile' do
    3.times { |index| learning_conversation(account, at: (index + 1).days.ago, inbox: inbox) }
    run = ask(limit: 2)
    expect(run.details['requested']).to eq(2)

    expect(read_all(run)).to have_attributes(items_processed: 2)
    expect(client).to have_received(:chat).twice
  end

  it 'neither reads nor charges again a conversation read before that did not change' do
    read = learning_conversation(account, at: 2.hours.ago, inbox: inbox)
    fresh = learning_conversation(account, at: 1.hour.ago, inbox: inbox)
    CrmAiLearningRead.mark!(read)
    read_all(ask)
    expect(client).to have_received(:chat).once
    expect(read_ids).to contain_exactly(read.id, fresh.id)

    expect(Crm::Ai::SelfLearningTargets.new(account, range: 30.days.ago..Time.current).size).to eq(0)
  end

  it 'goes on after a deploy from where it stopped, without reading twice' do
    stub_const("#{job}::BATCH", 1)
    3.times { |index| learning_conversation(account, at: (index + 1).days.ago, inbox: inbox) }
    run = ask
    job.perform_now(run.id, 1)
    run.reload.update_columns(updated_at: 1.hour.ago) # rubocop:disable Rails/SkipsModelValidations

    expect { job.resume_stalled }.to have_enqueued_job(job).with(run.id, 2)
    job.perform_now(run.id, 1) # the old chain wakes up late
    expect(run.reload.items_processed).to eq(1)

    expect(read_all(run)).to have_attributes(status: 'ok', items_processed: 3)
    expect(client).to have_received(:chat).exactly(3).times
  end

  it 'tries once a conversation the AI could not answer and goes on' do
    2.times { |index| learning_conversation(account, at: (index + 1).days.ago, inbox: inbox) }
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.failure(:timeout, usage: nil), answer)

    run = read_all(ask)

    expect(run.items_processed).to eq(1)
    expect(Crm::Ai::SelfLearningRequest.run_json(run)).to include(read: 1, skipped: 1, requested: 2)
    expect(client).to have_received(:chat).twice
  end

  it 'tries each conversation once when the AI fails in the middle of a batch' do
    stub_const("#{job}::BATCH", 3)
    conversations = Array.new(7) { |index| learning_conversation(account, at: (index + 1).days.ago, inbox: inbox) }
    allow(client).to receive(:chat).and_return(answer, Crm::Ai::Result.failure(:timeout, usage: nil), answer)
    run = ask

    [2, 5].each do |last|
      job.perform_now(run.id, 1)
      expect(run.reload.details['cursor_id']).to eq(conversations[last].id)
    end
    read_all(run)

    expect(client).to have_received(:chat).exactly(7).times
    expect(run).to have_attributes(status: 'ok', items_processed: 6, details: include('skipped' => 1))
    expect(read_ids).to match_array(conversations.map(&:id) - [conversations[1].id])
  end

  it 'stops by itself when it spent 30% more than the estimate' do
    allow(Crm::Ai::Pricing).to receive(:cost_cents).and_return(1)
    10.times { |index| learning_conversation(account, at: (index + 1).hours.ago, inbox: inbox) }
    answers_costing(4)
    run = read_all(ask)

    # Estimate 10, ceiling 13: the fourth reaches it (16) and nothing else is read.
    expect(run).to have_attributes(status: 'ok', items_processed: 4, stopped_code: 'cost_cap')
    expect(Crm::Ai::SelfLearningRequest.run_json(run)).to include(stopped: 'cost_cap', cost_cents: 16.0, cap_cents: 13.0)
    expect(reports.sole.content).to include('o custo chegou ao teto de US$ 0,13, 30% acima da estimativa')
  end

  it 'keeps what it read when the monthly limit ends in the middle, and says why it stopped' do
    2.times { |index| learning_conversation(account, at: (index + 1).hours.ago, inbox: inbox) }
    allow(client).to receive(:chat).and_return(answer, Crm::Ai::Result.blocked(:over_budget, usage: nil))
    run = read_all(ask)

    expect(run).to have_attributes(items_processed: 1, stopped_code: 'budget', details: include('stopped_over_budget' => 1))
    expect(read_ids.size).to eq(1)
  end

  it 'stops at the first call the provider refuses, counts no conversation and says what to do' do
    5.times { |index| learning_conversation(account, at: (index + 1).hours.ago, inbox: inbox) }
    allow(client).to receive(:chat) { refusal }
    run = read_all(ask)

    expect(client).to have_received(:chat).once
    expect(run).to have_attributes(status: 'error', error_code: 'unauthorized', skip_reason: nil, items_processed: 0)
    expect(run.details).not_to include('skipped', 'cursor_id')
    expect(Crm::Ai::SelfLearningRequest.run_json(run)).to include(stopped: 'unauthorized', skipped: 0)
    expect(reports.sole.content).to include('recusou a key desta conta', 'Configurações > Integrações')
    expect(reports.sole.content).not_to include('daqui a pouco')
    expect(read_ids).to be_empty
  end

  it 'keeps what it read when the credit at the provider ends in the middle' do
    3.times { |index| learning_conversation(account, at: (index + 1).hours.ago, inbox: inbox) }
    calls = 0
    allow(client).to receive(:chat) do
      calls += 1
      next refusal('payment_required') if calls > 1

      create(:crm_ai_usage, account: account, feature: 'self_learning', background_run_id: CrmAiBackgroundRun.current_id)
      answer
    end
    run = read_all(ask)

    expect(client).to have_received(:chat).twice
    expect(run).to have_attributes(status: 'ok', items_processed: 1, stopped_code: 'payment_required')
    expect(reports.sole.content).to include('li 1 conversa', 'Parei antes do fim: a conta no provedor de IA está sem crédito')
  end

  it 'reads nothing when the Curador was switched off meanwhile' do
    learning_conversation(account, inbox: inbox)
    run = ask
    setting.update!(self_learning_enabled: false)

    expect(read_all(run)).to have_attributes(status: 'skipped', skip_reason: 'off')
    expect(reports.sole.content).to include('foi desligado')
    expect(client).not_to have_received(:chat)
  end

  it 'waits for the daily audit that is already reading' do
    learning_conversation(account, inbox: inbox)
    audit = job.start!(account, 'daily_audit', date: Date.yesterday)
    audit.update_columns(started_at: 1.minute.ago) # rubocop:disable Rails/SkipsModelValidations
    run = ask

    expect { job.perform_now(run.id, 1) }.to have_enqueued_job(job).with(run.id, 1)
    expect(client).not_to have_received(:chat)
  end
end

require 'rails_helper'

RSpec.describe Crm::Ai::SelfLearningRequestJob do
  include ActiveJob::TestHelper

  let(:account) { create(:account, locale: 'pt_BR') }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:client) { instance_double(Crm::Ai::Client) }
  let!(:setting) { create(:crm_ai_setting, :active, account: account, self_learning_enabled: true) }
  let(:thread) { CrmAiTeamThread.create!(account: account, user: admin) }

  def answer(*items)
    Crm::Ai::Result.success(content: { items: items, company: [], memories: [] }.to_json, usage: nil)
  end

  def ask(ids)
    run = Crm::Ai::SelfLearningRequest.start!(account, ids, user: admin)
    thread.messages.create!(account_id: account.id, role: 'assistant', agent_kind: 'curator', content: 'Comecei',
                            actions: [{ type: 'learning_run', run_id: run.id, state: 'running', label: 'Lendo' }])
    run
  end

  def reports
    thread.messages.where(agent_kind: 'curator').where.not(content: 'Comecei')
  end

  before do
    allow(Crm::Ai::Client).to receive_messages(new: client, account_blocked_reason: nil)
  end

  it 'queues one reading at a time, shown at once as running' do
    run = nil
    expect { run = Crm::Ai::SelfLearningRequest.start!(account, [1, 2], user: admin) }.to have_enqueued_job(described_class)

    expect(run).to have_attributes(kind: 'self_learning', status: 'running')
    expect(run.details).to include('on_demand' => 1, 'requested' => 2, 'user_id' => admin.id)
    expect(Crm::Ai::SelfLearningRequest.latest(account)).to eq(run)
    expect { Crm::Ai::SelfLearningRequest.start!(account, [3]) }.to raise_error(Crm::Ai::SelfLearningRequest::Busy)
  end

  it 'reads the conversations, the newest first, and answers in the Central once' do
    old = learning_conversation(account, at: 2.hours.ago)
    recent = learning_conversation(account, at: 1.hour.ago)
    allow(client).to receive(:chat).and_return(answer({ title: '[TESTE] Trocas', content: 'Até 30 dias com a nota.' }), answer)
    run = ask([old.id, recent.id])

    described_class.perform_now(account.id, run.id, [old.id, recent.id])

    expect(run.reload).to have_attributes(status: 'ok', items_processed: 2, items_created: 1)
    expect(CrmKnowledgeSuggestion.last.source_conversation).to eq(recent)
    expect(CrmAiLearningRead.where(conversation_id: [old.id, recent.id]).count).to eq(2)
    expect(reports.sole.content).to include('Pronto: li 2 conversas e criei 1 sugestão')
    expect(reports.sole.actions.first).to include('route' => 'crm_ai_knowledge')
    expect(thread.messages.find_by(content: 'Comecei').actions.first['state']).to eq('done')
  end

  it 'answers once even when the job runs again' do
    conversation = learning_conversation(account)
    allow(client).to receive(:chat).and_return(answer)
    run = ask([conversation.id])
    described_class.perform_now(account.id, run.id, [conversation.id])

    expect { Crm::AiTeam::Curator::Report.new(run.reload).deliver }.not_to change(reports, :count)
    expect(Crm::Ai::SelfLearningRequest.run_json(run)).to include(status: 'ok', read: 1, created: 0, requested: 1)
  end

  it 'skips a conversation read meanwhile that did not change' do
    conversation = learning_conversation(account, at: 2.hours.ago)
    CrmAiLearningRead.mark!(conversation)
    allow(client).to receive(:chat)
    run = ask([conversation.id])

    described_class.perform_now(account.id, run.id, [conversation.id])

    expect(client).not_to have_received(:chat)
    expect(run.reload.items_processed).to eq(0)
  end

  it 'keeps what it read when the AI is blocked in the middle, and says why it stopped' do
    conversations = [learning_conversation(account, at: 1.hour.ago), learning_conversation(account, at: 2.hours.ago)]
    allow(client).to receive(:chat).and_return(answer, Crm::Ai::Result.blocked(:over_budget, usage: nil))
    run = ask(conversations.map(&:id))

    described_class.perform_now(account.id, run.id, conversations.map(&:id))

    expect(run.reload).to have_attributes(items_processed: 1, details: include('stopped' => 1, 'stopped_over_budget' => 1))
  end

  it 'reads nothing when the Curador was switched off meanwhile' do
    conversation = learning_conversation(account)
    run = ask([conversation.id])
    setting.update!(self_learning_enabled: false)

    described_class.perform_now(account.id, run.id, [conversation.id])

    expect(run.reload).to have_attributes(status: 'skipped', skip_reason: 'off')
    expect(reports.sole.content).to include('foi desligado')
  end

  it 'does nothing for a run that is no longer running' do
    run = ask([])
    run.update!(status: 'ok')

    expect { described_class.perform_now(account.id, run.id, []) }.not_to change(reports, :count)
  end
end

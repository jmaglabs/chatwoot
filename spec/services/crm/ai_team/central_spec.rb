require 'rails_helper'

RSpec.describe Crm::AiTeam::Central do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:analyst) { instance_double(Crm::AiTeam::Agents::Analyst) }

  def central(user)
    described_class.new(user.account_users.find_by(account: account))
  end

  def thread_of(user)
    CrmAiTeamThread.create!(account: account, user: user)
  end

  before do
    allow(Crm::AiTeam::Agents::Analyst).to receive(:new).and_return(analyst)
    allow(analyst).to receive(:answer).and_return(Crm::AiTeam::Reply.new(content: 'Foram 3.', actions: [{ type: 'link' }],
                                                                         payload: { period: 'today' }))
  end

  it 'saves the question and the answer and logs the activity' do
    thread = thread_of(admin)

    answer = central(admin).ask(thread, '  Quantas conversas hoje?  ')

    expect(answer).to have_attributes(role: 'assistant', agent_kind: 'analyst', content: 'Foram 3.', status: 'ok')
    expect(thread.messages.pluck(:role, :content)).to eq([['user', 'Quantas conversas hoje?'], ['assistant', 'Foram 3.']])
    expect(thread.reload.title).to eq('Quantas conversas hoje?')
    expect(thread.last_message_at).to be_present
    activity = CrmAiTeamActivity.last
    expect(activity).to have_attributes(agent_kind: 'analyst', kind: 'answer', status: 'done', user_id: admin.id,
                                        thread_id: thread.id, summary: 'Quantas conversas hoje?')
    expect(activity.payload).to eq('period' => 'today')
  end

  it 'sends the earlier messages of the chat as history' do
    thread = thread_of(admin)
    central(admin).ask(thread, 'primeira')
    central(admin).ask(thread, 'segunda')

    expect(analyst).to have_received(:answer).with('segunda', history: [{ role: 'user', content: 'primeira' },
                                                                        { role: 'assistant', content: 'Foram 3.' }])
  end

  it 'refuses a blank or too long question' do
    expect { central(admin).ask(thread_of(admin), ' ') }.to raise_error(described_class::InvalidQuestion)
    expect { central(admin).ask(thread_of(admin), 'a' * 2001) }.to raise_error(described_class::InvalidQuestion)
    expect(CrmAiTeamMessage.count).to eq(0)
  end

  # Every agent is available in this version, so these act as if the Organizador were not.
  def without_organizer
    stub_const('Crm::AiTeam::Catalog::AGENTS',
               Crm::AiTeam::Catalog::AGENTS.merge('organizer' => Crm::AiTeam::Catalog::AGENTS['organizer'].merge(available: false)))
  end

  it 'routes a question for an agent not in this version to the Analista' do
    without_organizer
    central(admin).ask(thread_of(admin), 'Encontre contatos duplicados')

    expect(CrmAiTeamMessage.last.agent_kind).to eq('analyst')
  end

  it 'explains when the chosen agent is not available yet' do
    without_organizer
    answer = central(admin).ask(thread_of(admin), 'Encontre contatos duplicados', agent_kind: 'organizer')

    expect(answer).to have_attributes(agent_kind: 'organizer', status: 'blocked', error_code: 'coming_soon')
    expect(answer.content).to eq(I18n.t('crm_ai_team.unusable.coming_soon', agent: I18n.t('crm_ai_team.agents.organizer')))
    expect(analyst).not_to have_received(:answer)
    expect(CrmAiTeamActivity.last.status).to eq('blocked')
  end

  it 'explains that the Auditor is not asked in the Central' do
    answer = central(admin).ask(thread_of(admin), 'Audite o atendimento de ontem', agent_kind: 'auditor')

    expect(answer).to have_attributes(agent_kind: 'auditor', status: 'blocked', error_code: 'not_in_chat')
    expect(answer.content).to eq(I18n.t('crm_ai_team.unusable.not_in_chat', agent: I18n.t('crm_ai_team.agents.auditor')))
    expect(analyst).not_to have_received(:answer)
  end

  it 'follows the role of the person and the switch of the agent' do
    answer = central(agent).ask(thread_of(agent), 'Quantas conversas?', agent_kind: 'analyst')
    expect(answer).to have_attributes(status: 'blocked', error_code: 'not_allowed')

    CrmAiTeamAgent.create!(account: account, kind: 'analyst', enabled: false)
    answer = central(admin).ask(thread_of(admin), 'Quantas conversas?')
    expect(answer).to have_attributes(status: 'blocked', error_code: 'agent_off')
    expect(analyst).not_to have_received(:answer)
  end

  it 'logs a blocked answer of the Analista as blocked' do
    allow(analyst).to receive(:answer).and_return(Crm::AiTeam::Reply.new(content: 'Números', status: 'blocked', error_code: :provider_missing))

    answer = central(admin).ask(thread_of(admin), 'Quantas conversas?')

    expect(answer).to have_attributes(status: 'blocked', error_code: 'provider_missing')
    expect(CrmAiTeamActivity.last).to have_attributes(status: 'blocked', payload: { 'error_code' => 'provider_missing' })
  end

  describe 'with the Prospector' do
    let(:prospector) { instance_double(Crm::AiTeam::Agents::Prospector) }
    let(:proposal) do
      Crm::AiTeam::Reply.new(content: 'Encontrei 2', activity_kind: 'proposal', activity_status: 'proposed',
                             payload: { query: 'clínicas', leads: [{ name: '[TESTE] A' }] },
                             actions: [{ type: 'approve', label: 'Criar os 2 leads' }, { type: 'list', label: 'Ver lista', items: [] },
                                       { type: 'reject', label: 'Descartar' }])
    end

    before do
      allow(Crm::AiTeam::Agents::Prospector).to receive(:new).and_return(prospector)
      allow(prospector).to receive(:answer).and_return(proposal)
    end

    it 'sends a search for companies to it and links the buttons to the proposal in the log' do
      answer = central(admin).ask(thread_of(admin), 'Ache 50 clínicas em Niterói')

      activity = CrmAiTeamActivity.last
      expect(activity).to have_attributes(agent_kind: 'prospector', kind: 'proposal', status: 'proposed')
      expect(answer.reload.actions.map { |action| [action['type'], action['activity_id']] })
        .to eq([['approve', activity.id], ['list', nil], ['reject', activity.id]])
    end

    it 'lets a person with Editar contatos ask it' do
      answer = central(agent).ask(thread_of(agent), 'Ache 50 clínicas em Niterói')

      expect(answer).to have_attributes(agent_kind: 'prospector', status: 'ok')
    end
  end

  describe 'with the suggest-only agents' do
    before { CrmAiSetting.for(account).update!(self_learning_enabled: true) }

    it 'routes the questions to the Supervisor, the Organizador and the Treinador, which answer without AI' do
      questions = { 'supervisor' => 'Quem está esperando na fila agora?', 'organizer' => 'Tem contatos duplicados ou cartões parados?',
                    'trainer' => 'O que os clientes mais perguntam?' }

      answers = questions.values.map { |question| central(admin).ask(thread_of(admin), question) }

      expect(answers.map { |answer| [answer.agent_kind, answer.status] }).to eq(questions.keys.map { |kind| [kind, 'ok'] })
      expect(CrmAiTeamActivity.where(kind: 'answer', status: 'done').pluck(:agent_kind)).to match_array(questions.keys)
      expect(CrmAiUsage.count).to eq(0)
      expect(analyst).not_to have_received(:answer)
    end

    it 'keeps the Treinador for administrators' do
      answer = central(agent).ask(thread_of(agent), 'O que os clientes mais perguntam?', agent_kind: 'trainer')

      expect(answer).to have_attributes(status: 'blocked', error_code: 'not_allowed')
    end
  end

  describe 'with the Treinador inside the Curador, Auditor e Treinador' do
    let(:curator_name) { I18n.t('crm_ai_team.agents.curator') }

    it 'answers the questions of the Treinador when the Curador is chosen, without AI' do
      CrmAiSetting.for(account).update!(self_learning_enabled: true)

      answer = central(admin).ask(thread_of(admin), 'O que os clientes mais perguntam?', agent_kind: 'curator')

      expect(answer).to have_attributes(agent_kind: 'trainer', status: 'ok')
      expect(CrmAiUsage.count).to eq(0)
    end

    it 'keeps answering an old chat or schedule of the Treinador while Aprender is on' do
      CrmAiSetting.for(account).update!(self_learning_enabled: true)

      answer = central(admin).ask(thread_of(admin), 'Resumo da semana', agent_kind: 'trainer')

      expect(answer).to have_attributes(agent_kind: 'trainer', status: 'ok')
    end

    it 'follows the switch Aprender and names the agent it is part of' do
      answer = central(admin).ask(thread_of(admin), 'O que os clientes mais perguntam?', agent_kind: 'trainer')

      expect(answer).to have_attributes(agent_kind: 'trainer', status: 'blocked', error_code: 'agent_off')
      expect(answer.content).to eq(I18n.t('crm_ai_team.unusable.agent_off_brain', agent: curator_name))
    end

    it 'sends the words of the Treinador to the Analista when Aprender is off' do
      central(admin).ask(thread_of(admin), 'O que os clientes mais perguntam?')

      expect(CrmAiTeamMessage.last.agent_kind).to eq('analyst')
    end
  end
end

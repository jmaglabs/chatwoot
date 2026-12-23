require 'rails_helper'

RSpec.describe CrmAiAgent do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }

  before { create(:crm_ai_provider_key, account: account) }

  it 'is a specialist by default and always keeps the handoff capability' do
    agent = create(:crm_ai_agent, account: account, capabilities: ['move_card'])

    expect(agent.capabilities).to contain_exactly('handoff', 'move_card')
    expect(agent.capability?('handoff')).to be(true)
    expect(agent.capability?('move_card')).to be(true)
    expect(agent.capability?('open_case')).to be(false)
  end

  it 'starts with only the handoff capability (actions are chosen per agent)' do
    expect(create(:crm_ai_agent, account: account).capabilities).to eq(['handoff'])
  end

  it 'validates sizes and capabilities' do
    agent = build(:crm_ai_agent, account: account, name: '', instructions: 'a' * 8_001, knowledge_scope: 'some',
                                 capabilities: ['send_money'])

    expect(agent).not_to be_valid
    expect(agent.errors.attribute_names).to include(:name, :instructions, :knowledge_scope, :capabilities)
  end

  describe 'what it reads of the knowledge base' do
    let(:item) { create(:crm_knowledge_item, account: account) }
    let(:file) { create(:crm_knowledge_file, account: account, text: 'Trocas em 30 dias') }

    def chosen(**choice)
      build(:crm_ai_agent, account: account, knowledge_scope: 'selected', **choice)
    end

    it 'is the whole base by default, without choices' do
      agent = create(:crm_ai_agent, account: account, knowledge_item_ids: [item.id])

      expect(agent).to have_attributes(knowledge_scope: 'all', knowledge_item_ids: [])
    end

    it 'asks for a choice and only takes what exists in the account and may be read by it' do
      other = create(:crm_ai_agent, account: account)
      private_item = create(:crm_knowledge_item, account: account, crm_ai_agent: other)

      expect(chosen).not_to be_valid
      expect(chosen.tap(&:valid?).errors.full_messages.to_sentence).to include(I18n.t('crm_ai_agents.errors.knowledge_choice_blank'))
      expect(chosen(knowledge_item_ids: [create(:crm_knowledge_item).id])).not_to be_valid
      expect(chosen(knowledge_file_ids: [create(:crm_knowledge_file).id])).not_to be_valid
      expect(chosen(knowledge_item_ids: [private_item.id])).not_to be_valid
      expect(chosen(knowledge_item_ids: [10**30])).not_to be_valid
      expect(chosen(knowledge_item_ids: [item.id, item.id.to_s], knowledge_file_ids: [file.id])).to be_valid
    end

    it 'stays without a base, and never goes to the whole one, when the last choice is deleted' do
      agent = chosen(knowledge_item_ids: [item.id], knowledge_file_ids: [file.id]).tap(&:save!)

      item.destroy!
      expect(agent.reload).to have_attributes(knowledge_item_ids: [], knowledge_file_ids: [file.id])
      file.destroy!
      expect(agent.reload).to have_attributes(knowledge_scope: 'selected', knowledge_file_ids: [])
      expect(CrmKnowledgeItem.readable_by(agent)).to be_empty
      expect { agent.update!(name: 'Outro', enabled: false) }.not_to raise_error
    end

    it 'turns its own articles off, instead of giving them to everybody, when it is deleted' do
      agent = create(:crm_ai_agent, account: account)
      item.update!(crm_ai_agent: agent)

      agent.destroy!

      expect(item.reload).to have_attributes(active: false, crm_ai_agent_id: nil)
    end
  end

  it 'only accepts a handoff team and agent of the same account' do
    other = create(:account)
    agent = build(:crm_ai_agent, account: account, handoff_team_id: create(:team, account: other).id,
                                 handoff_assignee_id: create(:user, account: other).id)

    expect(agent).not_to be_valid
    expect(agent.errors.attribute_names).to include(:handoff_team_id, :handoff_assignee_id)

    agent.assign_attributes(handoff_team_id: create(:team, account: account).id, handoff_assignee_id: create(:user, account: account).id)
    expect(agent).to be_valid
  end

  describe 'provider and model' do
    it 'are both required, with no default' do
      agent = build(:crm_ai_agent, account: account, provider: ' ', model: nil)

      expect(agent).not_to be_valid
      expect(agent.errors[:provider]).to eq([I18n.t('crm_ai_agents.errors.provider_blank')])
      expect(agent.errors[:model]).to eq([I18n.t('crm_ai_agents.errors.model_blank')])
    end

    it 'can be any provider the account has a key of' do
      Crm::Ai::AccountProvider::KEY_PROVIDERS.each do |provider|
        create(:crm_ai_provider_key, account: account, provider: provider) unless provider == 'openai'
        agent = build(:crm_ai_agent, account: account, provider: " #{provider} ", model: " #{Crm::Ai::AccountProvider.default_model_for(provider)} ")

        expect(agent).to be_valid
        expect(agent.provider).to eq(provider)
        expect(Crm::Ai::AccountProvider.for_agent(agent)).to be_configured
      end
    end

    it 'can be OpenRouter, with its one key turned on and a "maker/model" model' do
      allow(Crm::Ai::OpenrouterCatalog).to receive(:find).and_return(nil)
      key = create(:crm_ai_voice_key, account: account, provider: 'openrouter', api_key: 'fixture-openrouter-key')
      agent = build(:crm_ai_agent, account: account, provider: 'openrouter', model: 'acme/luna-mini')

      expect(agent).to be_valid
      expect(Crm::Ai::AccountProvider.for_agent(agent)).to be_configured
      expect(build(:crm_ai_agent, account: account, provider: 'openrouter', model: 'gpt-6-luna')).not_to be_valid

      key.update!(enabled: false)
      expect(agent).not_to be_valid
      expect(agent.errors[:provider]).to eq([I18n.t('crm_ai_agents.errors.provider_without_key')])
      expect(Crm::Ai::AccountProvider.for_agent(agent)).not_to be_configured
    end

    it 'cannot be a provider without a key in this account' do
      create(:crm_ai_provider_key, provider: 'gemini')
      agent = build(:crm_ai_agent, account: account, provider: 'gemini', model: 'gemini-3.5-flash-lite')

      expect(agent).not_to be_valid
      expect(agent.errors[:provider]).to eq([I18n.t('crm_ai_agents.errors.provider_without_key')])
    end

    it 'cannot mix a provider with a model of another one' do
      agent = build(:crm_ai_agent, account: account, model: 'claude-sonnet-5')

      expect(agent).not_to be_valid
      expect(agent.errors[:model]).to eq([I18n.t('crm_ai_agents.errors.model_of_other_provider')])
      expect(build(:crm_ai_agent, account: account, model: 'bad model!')).not_to be_valid
    end

    it 'stay saved when the key is removed, and the rest can still be edited' do
      agent = create(:crm_ai_agent, account: account)
      CrmAiProviderKey.sole.destroy!

      agent.reload.update!(instructions: 'Seja breve.')
      expect(agent).to have_attributes(provider: 'openai', model: 'gpt-6-luna')
      expect(agent.update(model: 'gpt-6-sol')).to be(false)
    end
  end

  it 'creates a hidden sender bot named after the agent and keeps the name in sync' do
    agent = create(:crm_ai_agent, account: account, name: 'Luna')
    bot = agent.agent_bot

    expect(bot).to have_attributes(account_id: account.id, name: 'Luna', outgoing_url: nil)
    expect(bot.crm_ai_agent?).to be(true)
    expect(bot.agent_bot_inboxes).to be_empty
    expect(AgentBot.without_crm_ai_agents).not_to include(bot)
    expect(AgentBot.without_crm_ai_agents).to include(create(:agent_bot, account: account))
  end

  it 'renames the same bot and keeps it when the agent is deleted' do
    agent = create(:crm_ai_agent, account: account, name: 'Luna')
    bot = agent.agent_bot

    agent.update!(name: 'Luna 2')
    expect(bot.reload.name).to eq('Luna 2')
    expect(AgentBot.where(account: account).count).to eq(1)

    agent.destroy!
    expect(AgentBot.exists?(bot.id)).to be(true)
  end

  it 'acts in an inbox as soon as it is linked, with no on/off switch, and makes the inbox a bot inbox' do
    agent = create(:crm_ai_agent, account: account)

    expect(described_class.active_for(inbox)).to be_nil
    expect(inbox.active_bot?).to be(false)

    agent.crm_ai_agent_inboxes.create!(inbox: inbox)
    expect(described_class.active_for(inbox)).to eq(agent)
    expect(inbox.reload.active_bot?).to be(true)
    expect(create(:conversation, account: account, inbox: inbox)).to be_pending
  end

  it 'allows several agents per inbox, the oldest first, and only inboxes of its account' do
    first = create(:crm_ai_agent, account: account)
    second = create(:crm_ai_agent, account: account)

    expect(second.crm_ai_agent_inboxes.create!(inbox: inbox)).to be_persisted
    first.crm_ai_agent_inboxes.create!(inbox: inbox)
    expect(second.crm_ai_agent_inboxes.build(inbox: inbox)).not_to be_valid
    expect(second.crm_ai_agent_inboxes.build(inbox: create(:inbox))).not_to be_valid
    expect(described_class.active_for(inbox)).to eq(first)
    expect(described_class.entry_agents([inbox, create(:inbox, account: account)])).to eq(inbox.id => first)
  end

  it 'routes only to other agents of the account and follows the conversation agent while reachable' do
    triage = create(:crm_ai_agent, account: account)
    triage.crm_ai_agent_inboxes.create!(inbox: inbox)
    finance = create(:crm_ai_agent, account: account, routing_description: ' Boletos e pagamentos ')
    other = create(:crm_ai_agent, account: account)

    expect(finance.routing_description).to eq('Boletos e pagamentos')
    expect(triage.routes.build(target_agent: triage)).not_to be_valid
    expect(triage.routes.build(target_agent: create(:crm_ai_agent))).not_to be_valid
    triage.routes.create!(target_agent: finance)

    conversation = create(:conversation, account: account, inbox: inbox)
    expect(described_class.for_conversation(conversation)).to eq(triage)
    CrmAiConversationAgent.assign!(conversation, finance, from: triage)
    expect(described_class.for_conversation(conversation)).to eq(finance)

    CrmAiConversationAgent.assign!(conversation, other, from: triage)
    expect(described_class.for_conversation(conversation)).to eq(triage)
  end

  describe 'exclusive automation mode per inbox' do
    let(:agent) { create(:crm_ai_agent, account: account) }
    let(:bot) { create(:agent_bot, account: account) }

    it 'refuses internal agents in an inbox with an external bot and the other way round' do
      AgentBotInbox.create!(inbox: inbox, agent_bot: bot)
      expect(inbox.automation_mode).to eq('external_bot')

      link = agent.crm_ai_agent_inboxes.build(inbox: inbox)
      expect(link).not_to be_valid
      expect(link.errors[:inbox_id].join).to include('Agent Bot')

      inbox.agent_bot_inbox.destroy!
      agent.crm_ai_agent_inboxes.create!(inbox: inbox)
      expect(inbox.reload.automation_mode).to eq('crm_ai_agents')

      bot_link = AgentBotInbox.new(inbox: inbox, agent_bot: bot)
      expect(bot_link).not_to be_valid
      expect(bot_link.errors[:base].join).to include(I18n.t('errors.inboxes.crm_ai_agents_provider'))
    end

    it 'ignores old internal links while an external bot answers and never connects a hidden agent bot' do
      agent.crm_ai_agent_inboxes.create!(inbox: inbox)
      AgentBotInbox.new(inbox: inbox, agent_bot: bot).save!(validate: false)

      expect(described_class.active_for(inbox)).to be_nil
      expect(inbox.automation_mode).to eq('external_bot')

      other_inbox = create(:inbox, account: account)
      expect(AgentBotInbox.new(inbox: other_inbox, agent_bot: agent.agent_bot)).not_to be_valid
      expect(inbox.automation_mode).not_to be_nil
      expect(create(:inbox, account: account).automation_mode).to be_nil
    end
  end

  describe 'hours and entry filters' do
    let(:shift) { { 'start' => '08:00', 'end' => '18:00', 'extra' => 'x' } }

    it 'saves 7 days, keeps only start and end and cleans the rest' do
      create(:label, account: account, title: 'vip')
      agent = create(:crm_ai_agent, account: account, schedule: [nil, shift, shift, shift, shift, shift, ''],
                                    closed_on_holidays: '1', out_of_hours_message: '  Voltamos já.  ',
                                    filters: { keywords: [' Boleto ', 'boleto', ''], include_labels: ['VIP'] })

      expect(agent.schedule).to eq([nil] + Array.new(5) { { 'start' => '08:00', 'end' => '18:00' } } + [nil])
      expect(agent).to have_attributes(closed_on_holidays: true, out_of_hours_message: 'Voltamos já.')
      expect(agent.filters).to eq('keywords' => ['boleto'], 'include_labels' => ['vip'])
    end

    it 'means always without a schedule and refuses one it cannot read' do
      expect(create(:crm_ai_agent, account: account, schedule: []).schedule).to be_nil

      agent = build(:crm_ai_agent, account: account, schedule: Array.new(7) { { 'start' => '25:00', 'end' => '18:00' } })
      expect(agent).not_to be_valid
      expect(agent.errors.attribute_names).to include(:schedule)

      closed = build(:crm_ai_agent, account: account, schedule: Array.new(7))
      expect(closed).not_to be_valid
      expect(closed.errors.attribute_names).to include(:schedule)
    end

    it 'refuses labels and funnels of another account and a long out of hours message' do
      other = create(:account)
      agent = build(:crm_ai_agent, account: account, out_of_hours_message: 'a' * 1001,
                                   filters: { include_labels: [create(:label, account: other).title],
                                              exclude_funnel_ids: [create(:crm_funnel, account: other).id] })

      expect(agent).not_to be_valid
      expect(agent.errors.attribute_names).to include(:filters, :out_of_hours_message)
    end
  end
end

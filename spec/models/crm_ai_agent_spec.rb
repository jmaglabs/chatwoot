require 'rails_helper'

RSpec.describe CrmAiAgent do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }

  it 'is off by default and always keeps the handoff capability' do
    agent = create(:crm_ai_agent, account: account, capabilities: ['move_card'])

    expect(agent.enabled).to be(false)
    expect(agent.max_replies_per_conversation).to eq(20)
    expect(agent.capabilities).to contain_exactly('handoff', 'move_card')
    expect(agent.capability?('handoff')).to be(true)
    expect(agent.capability?('move_card')).to be(false)
  end

  it 'validates sizes, capabilities and the reply limit' do
    agent = build(:crm_ai_agent, account: account, name: '', instructions: 'a' * 8_001, knowledge: 'a' * 30_001,
                                 capabilities: ['send_money'], max_replies_per_conversation: 0)

    expect(agent).not_to be_valid
    expect(agent.errors.attribute_names).to include(:name, :instructions, :knowledge, :capabilities, :max_replies_per_conversation)
    expect(build(:crm_ai_agent, account: account, knowledge: 'a' * 30_000)).to be_valid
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

  it 'finds the enabled agent of an inbox and makes the inbox a bot inbox' do
    agent = create(:crm_ai_agent, account: account)
    agent.crm_ai_agent_inboxes.create!(inbox: inbox)

    expect(described_class.active_for(inbox)).to be_nil
    expect(inbox.active_bot?).to be(false)

    agent.update!(enabled: true)
    expect(described_class.active_for(inbox)).to eq(agent)
    expect(inbox.reload.active_bot?).to be(true)
    expect(create(:conversation, account: account, inbox: inbox)).to be_pending
  end

  it 'allows one agent per inbox and only inboxes of its account' do
    create(:crm_ai_agent, account: account).crm_ai_agent_inboxes.create!(inbox: inbox)
    second = create(:crm_ai_agent, account: account)

    expect(second.crm_ai_agent_inboxes.build(inbox: inbox)).not_to be_valid
    expect(second.crm_ai_agent_inboxes.build(inbox: create(:inbox))).not_to be_valid
  end
end

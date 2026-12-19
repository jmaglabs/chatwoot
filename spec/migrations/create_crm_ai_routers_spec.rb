# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('db/migrate/20270108100000_create_crm_ai_routers')

RSpec.describe CreateCrmAiRouters do
  subject(:migration) { described_class.new }

  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }

  def agent(name, linked: true, **)
    create(:crm_ai_agent, account: account, name: name, **).tap { |item| item.crm_ai_agent_inboxes.create!(inbox: inbox) if linked }
  end

  def migrate
    ActiveRecord::Migration.suppress_messages { migration.send(:convert_triage_agents) }
  end

  it 'makes a router of a triage agent, with itself in doubt and the others as subjects' do
    front = agent('Recepção', role: 'triage', model: 'gpt-6-sol')
    finance = agent('Financeiro', routing_description: 'Boletos')
    same_name = agent('financeiro', linked: false)
    front.routes.create!(target_agent: same_name)
    migrate

    router = CrmAiRouter.sole
    expect(router).to have_attributes(account: account, name: 'Recepção', enabled: true, provider: 'openai', model: 'gpt-6-sol',
                                      fallback_agent: front, min_confidence: 60, context_messages: 8, inboxes: [inbox])
    expect(router.intents.map { |intent| [intent.crm_ai_agent, intent.name, intent.description] })
      .to eq([[finance, 'Financeiro', 'Boletos'], [same_name, "financeiro #{same_name.id}", 'financeiro']])
    expect(router.tap(&:valid?).errors.attribute_names - [:provider]).to be_empty
    expect(CrmAiAgent.active_for(inbox)).to eq(front)
    expect(CrmAiAgentInbox.where(inbox: inbox).count).to eq(2)
  end

  it 'does not change who answers when the triage agent is off' do
    agent('Recepção', role: 'triage', enabled: false)
    finance = agent('Financeiro')
    migrate

    expect(CrmAiRouter.sole).to have_attributes(enabled: false, inboxes: [])
    expect(CrmAiAgent.active_for(inbox)).to eq(finance)
  end

  it 'leaves alone a triage agent that works by itself and the other agents' do
    agent('Recepção', role: 'triage')
    migrate

    expect(CrmAiRouter.count).to eq(0)
  end
end

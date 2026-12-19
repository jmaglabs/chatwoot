require 'rails_helper'

RSpec.describe CrmAiRouter do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:sales) { create(:crm_ai_agent, account: account, name: 'Vendas') }
  let(:finance) { create(:crm_ai_agent, account: account, name: 'Financeiro') }
  let(:router) { create(:crm_ai_router, agent: finance, fallback_agent: sales, enabled: true) }

  def text(key)
    described_class.error_text(key)
  end

  it 'starts off, with 60% and 8 previous messages, and has no default provider' do
    router = described_class.new(account: account, name: 'Recepção')

    expect(router).to have_attributes(enabled: false, min_confidence: 60, context_messages: 8, provider: nil, model: nil)
    expect(router).not_to be_valid
    expect(router.errors.full_messages.join).to include(text(:provider_blank))
  end

  it 'refuses numbers and texts out of the limits' do
    { min_confidence: [-1, 101, 2.5], context_messages: [-1, 17], switch_message: ['a' * 1001], name: ['', 'a' * 81] }.each do |field, values|
      values.each do |value|
        router.assign_attributes(field => value)
        expect(router).not_to be_valid
        expect(router.errors[field]).to be_present
      end
      router.reload
    end
  end

  it 'only turns on with an intent and a fallback agent' do
    empty = create(:crm_ai_router, account: account)

    empty.enabled = true
    expect(empty).not_to be_valid
    expect(empty.errors.map(&:message)).to contain_exactly(text(:intents_blank), text(:fallback_blank))
  end

  it 'wants complete intents, with different names and agents of the account' do
    router.intents.build(name: 'financeiro ', description: 'x', crm_ai_agent: create(:crm_ai_agent))
    router.intents.build(examples: ['oi'] + (1..10).map(&:to_s))

    expect(router).not_to be_valid
    expect(router.errors.map(&:message)).to include(
      text(:intent_repeated), text(:intent_agent_invalid), text(:intent_name_blank), text(:intent_description_blank), text(:examples_invalid)
    )
    expect(described_class.new(account: account, fallback_agent: create(:crm_ai_agent)).tap(&:valid?).errors[:fallback_agent_id]).to be_present
  end

  it 'answers an inbox through its agents, first the fallback one, and in place of the agents linked there' do
    other = create(:crm_ai_agent, account: account)
    other.crm_ai_agent_inboxes.create!(inbox: inbox)
    router.crm_ai_router_inboxes.create!(inbox: inbox)

    expect(CrmAiAgent.active_for(inbox)).to eq(sales)
    expect(CrmAiAgent.entry_agents([inbox])).to eq(inbox.id => sales)
    expect(CrmAiAgent.reachable_ids(inbox)).to contain_exactly(sales.id, finance.id)
    expect(finance.answering_inboxes).to eq([inbox])
  end

  it 'answers with the next agent of the list when the fallback one is off, and with nobody while it is off itself' do
    router.crm_ai_router_inboxes.create!(inbox: inbox)
    sales.update!(enabled: false)
    expect(CrmAiAgent.active_for(inbox)).to eq(finance)

    router.reload.update!(enabled: false)
    expect(CrmAiAgent.active_for(inbox)).to be_nil
    expect(CrmAiAgent.entry_agents([inbox])).to eq({})
    expect(inbox.reload.automation_mode).to eq('crm_ai_agents')
  end

  it 'has one router per inbox, of the same account' do
    router.crm_ai_router_inboxes.create!(inbox: inbox)
    second = create(:crm_ai_router, account: account)

    expect(second.crm_ai_router_inboxes.build(inbox: inbox)).not_to be_valid
    expect(second.crm_ai_router_inboxes.build(inbox: create(:inbox))).not_to be_valid
  end

  it 'loses the intents of a deleted agent and gives back to the team what waited in its inboxes' do
    router.crm_ai_router_inboxes.create!(inbox: inbox)
    sales.destroy!

    expect(router.reload).to have_attributes(fallback_agent: nil, enabled: true)
    expect(CrmAiAgent.active_for(inbox)).to eq(finance)
    expect { finance.reload.destroy! }.to have_enqueued_job(Inboxes::ReleaseBotConversationsJob)
    expect(router.reload.intents).to be_empty
    expect(CrmAiAgent.active_for(inbox)).to be_nil
  end

  it 'gives the conversations back to the team when it is deleted' do
    router.crm_ai_router_inboxes.create!(inbox: inbox)

    expect { router.destroy! }.to have_enqueued_job(Inboxes::ReleaseBotConversationsJob)
    expect(inbox.reload.automation_mode).not_to eq('crm_ai_agents')
  end
end

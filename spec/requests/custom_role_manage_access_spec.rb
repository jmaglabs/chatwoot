require 'rails_helper'

# The areas the fixed Agent role does not manage (CustomRole::MANAGE_PERMISSIONS): a role opens
# each one with its permission, and the server refuses it without, whatever the screen shows.
RSpec.describe 'Areas a custom role manages', type: :request do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:inbox, account: account) }
  let(:level) { %w[conversation_manage contact_view] }
  let(:custom_role) { create(:custom_role, account: account, permissions: level) }

  before do
    create(:inbox_member, inbox: inbox, user: agent)
    agent.account_users.find_by(account: account).update!(custom_role: custom_role)
  end

  def api(verb, path, **params)
    public_send(verb, "/api/v1/accounts/#{account.id}/#{path}", params: params, headers: agent.create_new_auth_token,
                                                                as: verb == :get ? nil : :json)
    response.status
  end

  def grant(*keys)
    custom_role.update!(permissions: level + keys)
  end

  describe 'team settings' do
    let(:requests) do
      {
        label: -> { api(:post, 'labels', label: { title: 'teste-funcao' }) },
        team: -> { api(:post, 'teams', team: { name: 'Time teste' }) },
        attribute: lambda {
          api(:post, 'custom_attribute_definitions',
              custom_attribute_definition: { attribute_display_name: 'Pedido', attribute_key: 'pedido_teste',
                                             attribute_model: 'conversation_attribute', attribute_display_type: 'text' })
        }
      }
    end

    it 'refuses each one without its permission' do
      expect(requests.values.map(&:call)).to all(eq(401))
    end

    it 'opens each one with its permission only' do
      grant('label_manage')
      expect(requests[:label].call).to eq(200)
      expect(requests[:team].call).to eq(401)

      grant('team_manage', 'custom_attribute_manage')
      expect(requests[:team].call).to eq(200)
      expect(requests[:attribute].call).to eq(200)
    end
  end

  describe 'automations' do
    def rule(*actions)
      { name: 'Teste', event_name: 'conversation_created',
        conditions: [{ attribute_key: 'status', filter_operator: 'equal_to', values: ['open'], query_operator: nil }],
        actions: actions.map { |name, value| { action_name: name, action_params: [value] } } }
    end

    it 'refuses them without the permission' do
      expect(api(:post, 'automation_rules', **rule(%w[add_label teste]))).to eq(401)
    end

    it 'allows only the actions the role allows, and never a webhook' do
      grant('automation_manage')
      expect(api(:post, 'automation_rules', **rule(%w[add_label teste]))).to eq(401)

      grant('automation_manage', 'conversation_update')
      expect(api(:post, 'automation_rules', **rule(%w[add_label teste]))).to eq(200)
      expect(api(:post, 'automation_rules', **rule(%w[send_webhook_event https://example.com/teste]))).to eq(401)
    end

    it 'does not change or delete a rule with actions the role does not allow' do
      webhook = create(:automation_rule, account: account,
                                         actions: [{ 'action_name' => 'send_webhook_event', 'action_params' => ['https://example.com/teste'] }])
      grant('automation_manage', 'conversation_update')

      expect(api(:delete, "automation_rules/#{webhook.id}")).to eq(401)
      expect(webhook.reload).to be_persisted
    end

    it 'is dropped from a role that does not see every conversation' do
      custom_role.update!(permissions: %w[conversation_participating_manage automation_manage])

      expect(custom_role.reload.permissions).to eq(['conversation_participating_manage'])
    end
  end

  describe 'inbox campaigns' do
    let!(:mine) { create(:campaign, account: account, inbox: inbox) }
    let!(:other) { create(:campaign, account: account) }

    it 'refuses them without the permission' do
      expect(api(:get, 'campaigns')).to eq(401)
    end

    it 'shows and changes only the campaigns of the inboxes the person is in' do
      grant('campaign_manage')

      expect(api(:get, 'campaigns')).to eq(200)
      expect(response.parsed_body.pluck('id')).to eq([mine.display_id])
      expect(api(:get, "campaigns/#{other.display_id}")).to eq(404)
      expect(api(:post, 'campaigns', campaign: { title: 'Teste', message: 'Oi', inbox_id: other.inbox_id })).to eq(401)
      expect(api(:patch, "campaigns/#{mine.display_id}", campaign: { inbox_id: other.inbox_id })).to eq(401)
    end
  end

  describe 'funnel campaigns' do
    let(:funnel) { create(:crm_funnel, :with_stages, account: account) }
    let(:other_funnel) { create(:crm_funnel, :with_stages, account: account) }
    let!(:in_reach) { create(:crm_campaign, account: account, audience: { funnel_id: funnel.id, inbox_ids: [inbox.id] }) }
    let!(:out_of_reach) { create(:crm_campaign, account: account, audience: { funnel_id: other_funnel.id }) }

    before do
      create(:crm_funnel_member, funnel: funnel, user: agent)
      grant('crm_view', 'campaign_manage')
    end

    it 'shows only the campaigns of the funnels the person sees' do
      expect(api(:get, 'crm/campaigns')).to eq(200)
      expect(response.parsed_body['payload'].pluck('id')).to eq([in_reach.id])
      expect(api(:get, "crm/campaigns/#{out_of_reach.id}")).to eq(404)
    end

    it 'writes the audience only with a funnel it sees and the inboxes of the person' do
      expect(api(:post, 'crm/campaigns', name: 'Teste', kind: 'message', content: 'Oi', audience: { funnel_id: other_funnel.id })).to eq(401)
      outsider_inbox = create(:inbox, account: account)
      expect(api(:post, 'crm/campaigns', name: 'Teste', kind: 'message', content: 'Oi',
                                         audience: { funnel_id: funnel.id, inbox_ids: [outsider_inbox.id] })).to eq(401)

      expect(api(:post, 'crm/campaigns', name: 'Teste', kind: 'message', content: 'Oi', audience: { funnel_id: funnel.id })).to eq(201)
      expect(CrmCampaign.order(:id).last.audience['inbox_ids']).to eq([inbox.id])
    end

    it 'does not start a draft that reaches every inbox' do
      every_inbox = create(:crm_campaign, account: account, audience: { funnel_id: funnel.id })

      expect(api(:post, "crm/campaigns/#{every_inbox.id}/start")).to eq(401)
      expect(every_inbox.reload).to be_draft
    end
  end

  describe 'help center' do
    let!(:portal) { create(:portal, account: account, name: 'Ajuda') }

    it 'changes the portals only with the permission' do
      expect(api(:patch, "portals/#{portal.slug}", portal: { name: 'Outra' })).to eq(401)

      grant('knowledge_base_manage')
      expect(api(:patch, "portals/#{portal.slug}", portal: { name: 'Outra' })).to eq(200)
      expect(portal.reload.name).to eq('Outra')
    end
  end

  describe 'AI agents' do
    before { create(:crm_ai_provider_key, account: account) }

    let(:paths) { %w[crm/ai_agents crm/ai_routers crm/knowledge_items crm/knowledge_suggestions crm/ai_tools crm/ai_settings] }

    it 'refuses them without the permission' do
      expect(paths.map { |path| api(:get, path) }).to all(eq(401))
    end

    it 'opens agents and knowledge, and keeps the AI settings and tools with administrators' do
      grant('ai_agent_manage')

      expect(paths.map { |path| api(:get, path) }).to all(eq(200))
      expect(api(:patch, 'crm/ai_settings', enabled: true)).to eq(401)
      expect(api(:post, 'crm/ai_tools', name: 'Teste', url: 'https://example.com/teste')).to eq(401)
    end

    it 'chooses who answers only in the inboxes the person is in' do
      grant('ai_agent_manage')
      outsider_inbox = create(:inbox, account: account)

      expect(api(:get, "inboxes/#{inbox.id}/ai_agents")).to eq(200)
      expect(api(:get, "inboxes/#{outsider_inbox.id}/ai_agents")).to eq(401)
    end
  end

  it 'keeps these areas closed to who has no custom role' do
    agent.account_users.find_by(account: account).update!(custom_role: nil)

    expect([api(:post, 'labels', label: { title: 'teste' }), api(:get, 'campaigns'), api(:get, 'crm/ai_agents')]).to all(eq(401))
  end
end

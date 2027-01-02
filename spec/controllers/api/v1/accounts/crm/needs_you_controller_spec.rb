require 'rails_helper'

RSpec.describe 'CRM needs you API', type: :request do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let!(:admin) { create(:user, account: account, role: :administrator) }
  let(:member) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:inbox, account: account) }
  let!(:ai_agent) do
    create(:crm_ai_agent, account: account).tap { |item| item.crm_ai_agent_inboxes.create!(inbox: inbox) }
  end
  let(:handed_off) { create(:conversation, account: account, inbox: inbox, status: :open, assignee: nil) }
  let(:other) { create(:conversation, account: account, inbox: inbox, status: :open, assignee: nil) }
  let(:tool) { create(:crm_ai_tool, :action, account: account) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/needs_you" }

  before do
    create(:crm_ai_setting, :active, :with_api_key, account: account)
    create(:inbox_member, inbox: inbox, user: member)
    create(:crm_ai_handoff, account: account, conversation: handed_off, crm_ai_agent: ai_agent, reason: 'customer_asked')
    # Two actions of the conversation that asks for help, one of another.
    approval(handed_off, 'A1')
    approval(handed_off, 'A2')
    approval(other, 'B1')
    proposal(conversation: other, user: member)
    proposal(conversation: nil, user: admin)
    create(:crm_knowledge_suggestion, account: account)
    CrmAiBudgetAlert.create!(account: account, percent: 80, month: Crm::Ai::Budget.current_month(account),
                             budget_cents: 2_500, spent_cents: 2_000)
  end

  def approval(conversation, order)
    CrmAiActionApproval.create!(account: account, crm_ai_agent: ai_agent, conversation: conversation, crm_ai_tool: tool,
                                label: 'Cancelar pedido', arguments: { 'order_id' => order })
  end

  def proposal(conversation:, user:)
    CrmAiTeamActivity.create!(account: account, agent_kind: 'analyst', kind: 'proposal', status: 'proposed',
                              conversation_id: conversation&.id, user: user)
  end

  def counts(user)
    get path, headers: user.create_new_auth_token
    expect(response).to have_http_status(:ok)
    response.parsed_body.symbolize_keys
  end

  def only_in(user, *systems)
    user.account_users.find_by!(account: account).update!(systems: systems)
  end

  it 'counts everything for an administrator, a conversation once in the total' do
    # handed_off + other (approvals and proposal) + the proposal without conversation + knowledge + budget.
    expect(counts(admin)).to eq(guidance: 1, approvals: 3, team: 2, comments: 0, reviews: 0, knowledge: 1, budget: 1,
                                decide: 6, total: 5)
  end

  it 'counts for an agent only what attending opens, and the proposals they asked for' do
    expect(counts(member)).to eq(guidance: 1, approvals: 0, team: 1, comments: 0, reviews: 0, knowledge: 0, budget: 0,
                                 decide: 1, total: 2)
  end

  it 'counts the decisions for who manages the AI agents without the attendance' do
    role = create(:custom_role, account: account, permissions: %w[conversation_participating_manage ai_agent_manage])
    member.account_users.find_by!(account: account).update!(custom_role: role)

    expect(counts(member)).to eq(guidance: 0, approvals: 3, team: 0, comments: 0, reviews: 0, knowledge: 1, budget: 0,
                                 decide: 4, total: 3)
  end

  it 'counts outside the Chat only what is of every system' do
    role = create(:custom_role, account: account, permissions: %w[conversation_participating_manage ai_agent_manage])
    member.account_users.find_by!(account: account).update!(custom_role: role, systems: %w[social])
    # What the Curador found for the Cérebro is of every system; what is about a contact is of the Chat.
    create(:crm_knowledge_suggestion, :company_memory, account: account)
    create(:crm_knowledge_suggestion, :contact_memory, account: account)

    expect(counts(member)).to eq(guidance: 0, approvals: 0, team: 0, comments: 0, reviews: 0, knowledge: 2, budget: 0,
                                 decide: 2, total: 2)

    only_in(member, 'chat')
    expect(counts(member)).to include(approvals: 3, knowledge: 3)
  end

  it 'counts outside the Chat only the proposals of the agents that work for every system' do
    only_in(member, 'social')
    CrmAiTeamActivity.create!(account: account, agent_kind: 'curator', kind: 'proposal', status: 'proposed', user: member)

    # The conversation that asks for help and the proposal of the Analista are of the Chat.
    expect(counts(member)).to eq(guidance: 0, approvals: 0, team: 1, comments: 0, reviews: 0, knowledge: 0, budget: 0,
                                 decide: 1, total: 1)

    only_in(member, 'chat')
    expect(counts(member)).to include(guidance: 1, team: 2)
  end

  it 'leaves out what belongs to a module that is off' do
    account.disable_features!('ai_agents')

    expect(counts(admin)).to include(guidance: 0, approvals: 0, team: 0, knowledge: 0, budget: 0, total: 0)
  end

  it 'counts the comments and the Google reviews that wait for someone' do
    channel = create(:channel_instagram, account: account, auth_type: 'unified_login', instagram_id: 'ig-1',
                                         provider_name: 'minhaloja', expires_at: nil)
    create(:inbox_member, inbox: channel.inbox, user: member)
    post = create(:instagram_post, inbox: channel.inbox)
    create(:instagram_comment, instagram_post: post, ai_note: 'Precisa de uma pessoa')
    suggested = create(:instagram_comment, instagram_post: post)
    create(:instagram_comment_automation, inbox: channel.inbox, ai_mode: 'suggest')
      .runs.create!(account: account, instagram_comment: suggested, person_external_id: 'person-1', ai_reply: 'Temos sim!',
                    needs_approval: true)
    create(:instagram_comment, instagram_post: post)
    profile = create(:google_business_profile, account: account,
                                               google_business_connection: create(:google_business_connection, :connected, account: account))
    create(:google_business_review, google_business_profile: profile)
    create(:google_business_review, :replied, google_business_profile: profile)

    expect(counts(member)).to include(comments: 2, reviews: 1)

    # They are of the social media: who only has the Chat does not count them.
    only_in(member, 'chat')
    expect(counts(member)).to include(guidance: 1, comments: 0, reviews: 0, decide: 1, total: 2)

    only_in(member, 'social')
    expect(counts(member)).to include(guidance: 0, team: 0, comments: 2, reviews: 1, decide: 3, total: 3)
  end

  it 'is only for the people of the account' do
    outsider = create(:user, account: create(:account), role: :administrator)

    get path, headers: outsider.create_new_auth_token

    expect(response).to have_http_status(:unauthorized)
  end
end

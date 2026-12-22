require 'rails_helper'

RSpec.describe 'CRM AI team activities API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/ai_team_activities" }

  def activity(user, **attrs)
    CrmAiTeamActivity.create!({ account: account, agent_kind: 'analyst', kind: 'answer', status: 'done', user: user,
                                summary: 'Pergunta' }.merge(attrs))
  end

  it 'shows the whole account to administrators, newest first, with filters' do
    mine = activity(admin)
    theirs = activity(agent, status: 'blocked')
    CrmAiTeamActivity.create!(account: create(:account), agent_kind: 'analyst', kind: 'answer', status: 'done')

    get path, headers: admin.create_new_auth_token
    expect(response.parsed_body['payload'].pluck('id')).to eq([theirs.id, mine.id])
    expect(response.parsed_body['payload'].first['user']).to eq('id' => agent.id, 'name' => agent.available_name)

    get path, params: { status: 'blocked' }, headers: admin.create_new_auth_token
    expect(response.parsed_body['payload'].pluck('id')).to eq([theirs.id])
  end

  it 'shows the others only what they asked' do
    activity(admin)
    theirs = activity(agent)

    get path, headers: agent.create_new_auth_token

    expect(response.parsed_body['payload'].pluck('id')).to eq([theirs.id])
  end

  it 'links a note to the number of its conversation' do
    conversation = create(:conversation, account: account)
    activity(admin, agent_kind: 'assistant', kind: 'note', conversation_id: conversation.id)

    get path, headers: admin.create_new_auth_token

    expect(response.parsed_body['payload'].first['conversation_display_id']).to eq(conversation.display_id)
  end
end

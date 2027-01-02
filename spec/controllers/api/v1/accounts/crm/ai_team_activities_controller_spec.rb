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

  it 'shows the answers of the Treinador under the Curador, Auditor e Treinador' do
    trainer = activity(admin, agent_kind: 'trainer')
    curator = activity(admin, agent_kind: 'curator')
    activity(admin)

    get path, params: { agent_kind: 'curator' }, headers: admin.create_new_auth_token
    expect(response.parsed_body['payload'].pluck('id')).to eq([curator.id, trainer.id])

    get path, params: { agent_kind: 'trainer' }, headers: admin.create_new_auth_token
    expect(response.parsed_body['payload'].pluck('id')).to eq([trainer.id])
  end

  it 'shows the others only what they asked' do
    activity(admin)
    theirs = activity(agent)

    get path, headers: agent.create_new_auth_token

    expect(response.parsed_body['payload'].pluck('id')).to eq([theirs.id])
  end

  it 'shows outside the Chat only what is of the agents that work for every system' do
    agent.account_users.find_by!(account: account).update!(systems: %w[social])
    activity(agent)
    activity(agent, agent_kind: 'assistant', kind: 'note')
    shared = activity(agent, agent_kind: 'curator')
    proposal = activity(agent, agent_kind: 'prospector', kind: 'proposal', status: 'proposed',
                               payload: { query: 'clínicas', leads: [{ name: '[TESTE] Clínica', phone: '+5521966777001' }] })

    get path, headers: agent.create_new_auth_token
    expect(response.parsed_body['payload'].pluck('id')).to eq([shared.id])

    post "#{path}/#{proposal.id}/approve", headers: agent.create_new_auth_token
    expect(response).to have_http_status(:not_found)
    expect(proposal.reload.status).to eq('proposed')
    expect(Contact.where(account: account).count).to eq(0)
  end

  it 'links a note to the number of its conversation' do
    conversation = create(:conversation, account: account)
    activity(admin, agent_kind: 'assistant', kind: 'note', conversation_id: conversation.id)

    get path, headers: admin.create_new_auth_token

    expect(response.parsed_body['payload'].first['conversation_display_id']).to eq(conversation.display_id)
  end

  describe 'approve and reject' do
    let(:proposal) do
      activity(agent, agent_kind: 'prospector', kind: 'proposal', status: 'proposed',
                      payload: { query: 'clínicas', leads: [{ name: '[TESTE] Clínica', phone: '+5521966777001' }] })
    end

    it 'creates the leads of a proposal for who asked it, once' do
      post "#{path}/#{proposal.id}/approve", headers: agent.create_new_auth_token

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include('status' => 'approved', 'result' => { 'created' => 1, 'skipped' => {} })
      expect(response.parsed_body['decided_by']).to eq('id' => agent.id, 'name' => agent.available_name)
      expect(Contact.find_by(account: account, phone_number: '+5521966777001')).to be_lead

      post "#{path}/#{proposal.id}/approve", headers: agent.create_new_auth_token
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['message']).to eq(I18n.t('crm_ai_team.errors.already_decided'))
    end

    it 'lets an administrator discard a proposal of someone else' do
      post "#{path}/#{proposal.id}/reject", headers: admin.create_new_auth_token

      expect(response.parsed_body['status']).to eq('rejected')
      expect(Contact.where(account: account).count).to eq(0)
    end

    it 'hides the proposals of others from who is not an administrator' do
      other = create(:user, account: account, role: :agent)

      post "#{path}/#{proposal.id}/approve", headers: other.create_new_auth_token

      expect(response).to have_http_status(:not_found)
      expect(proposal.reload.status).to eq('proposed')
    end

    it 'does not run an answer as if it were a proposal' do
      post "#{path}/#{activity(admin).id}/approve", headers: admin.create_new_auth_token

      expect(response).to have_http_status(:forbidden)
    end
  end
end

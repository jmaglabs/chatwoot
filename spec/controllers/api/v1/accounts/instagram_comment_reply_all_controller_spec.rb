require 'rails_helper'

# Meta and the AI are always simulated.
RSpec.describe 'Instagram comments: reply to all with AI', type: :request do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:team_member) { create(:user, account: account, role: :agent) }
  let(:channel) do
    create(:channel_instagram, account: account, auth_type: 'unified_login', instagram_id: 'ig-1', provider_name: 'minhaloja', expires_at: nil)
  end
  let(:inbox) { channel.inbox }
  let(:instagram_post) { create(:instagram_post, inbox: inbox) }
  let!(:comment) { create(:instagram_comment, instagram_post: instagram_post) }
  let(:client) { instance_double(Crm::Ai::Client, blocked_reason: nil, provider: main) }
  let(:main) { Crm::Ai::AccountProvider.new(account, provider: 'openai', model: 'gpt-6-luna', key: nil) }

  before do
    create(:inbox_member, inbox: inbox, user: admin)
    create(:inbox_member, inbox: inbox, user: team_member)
    allow(Crm::Ai::Client).to receive(:new).and_return(client)
  end

  def call(method, user: admin, **params)
    public_send(method, "/api/v1/accounts/#{account.id}/instagram_comment_reply_all",
                params: { inbox_id: inbox.id, **params }, headers: user.create_new_auth_token, as: method == :get ? nil : :json)
  end

  def body
    response.parsed_body
  end

  it 'is only for administrators' do
    %i[get post delete].each do |method|
      call(method, user: team_member)
      expect(response).to have_http_status(:unauthorized)
    end
  end

  it 'says that the agent is off, and starts nothing' do
    call(:get)
    expect(body['estimate']).to include('count' => 1, 'comments' => 1, 'problem' => 'agent_off')
    expect(body['estimate']['total_cents']).to be > 0

    call(:post, count: 1)
    expect(response).to have_http_status(:unprocessable_entity)
    expect(CrmAiBackgroundRun.count).to eq(0)
  end

  it 'starts, shows and stops the run' do
    InstagramCommentAgent.create!(account: account, enabled: true)

    expect { call(:post, count: 1) }.to have_enqueued_job(Instagram::Comments::ReplyAllJob)
    expect(body['run']).to include('status' => 'running', 'total' => 1, 'processed' => 0, 'inbox_id' => inbox.id)

    call(:post, count: 1)
    expect(body['code']).to eq('busy')

    call(:delete)
    expect(body['run']).to include('stopped' => 'cancelled')
    expect(comment.reload).to have_attributes(ai_tried_at: nil, awaiting_reply?: true)
  end

  it 'does not reach the inbox of another account' do
    other = create(:inbox)
    call(:get, inbox_id: other.id)
    expect(response).to have_http_status(:not_found)
  end

  it 'filters and marks in the comments what needs a person' do
    comment.update!(ai_note: 'sensitive', ai_tried_at: Time.current)
    create(:instagram_comment, instagram_post: instagram_post)

    get "/api/v1/accounts/#{account.id}/instagram_comments", params: { inbox_id: inbox.id, filter: 'needs_you' },
                                                             headers: admin.create_new_auth_token

    expect(body['payload'].sole).to include('id' => comment.id, 'needs_you' => true)
    expect(body['payload'].sole['ai']['note']).to be_present
  end
end

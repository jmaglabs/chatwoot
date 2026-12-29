require 'rails_helper'

RSpec.describe 'Inbox WhatsApp Flows API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:channel) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
  end
  let(:inbox) { channel.inbox }
  let(:url) { "/api/v1/accounts/#{account.id}/inboxes/#{inbox.id}/whatsapp_flows" }
  let!(:flow) { create(:whatsapp_flow, inbox: inbox, flow_id: '501', name: 'Cadastro', synced_at: Time.zone.parse('2026-12-17 10:00')) }

  it 'lists the Flows of the inbox' do
    create(:whatsapp_flow)

    get url, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['payload'].pluck('name')).to eq(['Cadastro'])
    expect(response.parsed_body).to include('synced_at' => flow.synced_at.to_i)
  end

  it 'syncs from Meta' do
    sync = instance_double(Whatsapp::Flows::SyncService, perform: WhatsappFlow.where(id: flow.id))
    allow(Whatsapp::Flows::SyncService).to receive(:new).with(inbox).and_return(sync)

    post "#{url}/sync", headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['payload'].first['flow_id']).to eq('501')
  end

  it 'shows a refused token on sync in our words, with the inbox to fix' do
    channel.update!(provider_config: channel.provider_config.merge('source' => 'manual', 'app_secret' => 'secret'))
    expired = { error: { message: 'Error validating access token: Session has expired', type: 'OAuthException', code: 190, error_subcode: 463 } }
    stub_request(:get, %r{graph.facebook.com/.*/123456789/flows})
      .to_return(status: 400, headers: { 'Content-Type' => 'application/json' }, body: expired.to_json)

    post "#{url}/sync", headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body).to include(
      'error' => I18n.t('whatsapp_meta_errors.token_expired', inbox: inbox.name), 'error_kind' => 'token', 'inbox_id' => inbox.id
    )
    expect(response.body).not_to include('Session has expired')
    expect(channel).to be_meta_token_rejected
  end

  it 'shows other Meta errors without the raw Meta text' do
    stub_request(:get, %r{graph.facebook.com/.*/123456789/flows})
      .to_return(status: 400, headers: { 'Content-Type' => 'application/json' },
                 body: { error: { message: '(#4) Application request limit reached', code: 4 } }.to_json)

    post "#{url}/sync", headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body).to include('error' => I18n.t('whatsapp_meta_errors.rate_limit'), 'error_kind' => 'rate_limit')
    expect(channel).not_to be_meta_token_rejected
  end

  it 'saves where each answer is copied' do
    patch "#{url}/#{flow.id}", params: { contact_mapping: { full_name: 'name', email: '', plan: 'email' } },
                               headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(flow.reload.contact_mapping).to eq('full_name' => 'name', 'plan' => 'email')
  end

  it 'ignores fields the Flow does not have' do
    patch "#{url}/#{flow.id}", params: { contact_mapping: { full_name: 'name', ghost: 'email' } }, headers: admin.create_new_auth_token, as: :json

    expect(flow.reload.contact_mapping).to eq('full_name' => 'name')
  end

  it 'rejects an unknown target' do
    patch "#{url}/#{flow.id}", params: { contact_mapping: { full_name: 'phone_number' } }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_entity)
  end

  it 'is limited to administrators' do
    create(:inbox_member, inbox: inbox, user: agent)

    get url, headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unauthorized)
  end

  it 'refuses inboxes that are not WhatsApp Cloud API' do
    api_inbox = create(:channel_api, account: account).inbox

    get "/api/v1/accounts/#{account.id}/inboxes/#{api_inbox.id}/whatsapp_flows", headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_entity)
  end

  it 'lists the Flows of the account for lead rules, to administrators only' do
    get "/api/v1/accounts/#{account.id}/whatsapp_flows", headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['payload'].first).to include('name' => 'Cadastro', 'inbox_name' => inbox.name)

    get "/api/v1/accounts/#{account.id}/whatsapp_flows", headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)
  end

  describe 'Flow management' do
    let(:graph) { %r{https://graph\.facebook\.com/v\d+\.\d+} }
    let(:json_headers) { { 'Content-Type' => 'application/json' } }
    let!(:draft) { create(:whatsapp_flow, inbox: inbox, flow_id: '601', name: 'Rascunho', status: 'DRAFT') }
    let(:auth) { admin.create_new_auth_token }

    def stub_meta(method, path, body: { success: true }, status: 200)
      stub_request(method, %r{#{graph}/#{path}}).to_return(status: status, headers: json_headers, body: body.to_json)
    end

    def stub_details(meta_id, status:, errors: [], then_status: nil)
      details = { id: meta_id, name: 'Rascunho', status: status, categories: ['SURVEY'], validation_errors: errors }
      stub = stub_meta(:get, "#{meta_id}\\?fields=", body: details)
      stub.then.to_return(status: 200, headers: json_headers, body: details.merge(status: then_status).to_json) if then_status
      stub_meta(:get, "#{meta_id}/assets", body: { data: [] })
    end

    it 'creates a Flow with name and categories' do
      stub_meta(:post, '123456789/flows', body: { id: '777', success: true, validation_errors: [] })
      stub_details('777', status: 'DRAFT')

      post url, params: { name: 'Pesquisa NPS', categories: %w[SURVEY OTHER] }, headers: auth, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include('flow_id' => '777', 'status' => 'DRAFT')
      expect(a_request(:post, %r{#{graph}/123456789/flows}).with(body: { name: 'Pesquisa NPS', categories: %w[SURVEY OTHER] })).to have_been_made
      expect(WhatsappFlow.find_by(inbox_id: inbox.id, flow_id: '777')).to be_present
    end

    it 'explains a name that is too long' do
      post url, params: { name: 'a' * 201, categories: ['OTHER'] }, headers: auth, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['error']).to include('200')
    end

    it 'clones a Flow of the inbox' do
      stub_meta(:post, '123456789/flows', body: { id: '778', success: true })
      stub_details('778', status: 'DRAFT')

      post url, params: { name: 'Cópia', categories: ['SIGN_UP'], clone_flow_id: flow.id }, headers: auth, as: :json

      expect(response).to have_http_status(:ok)
      expect(a_request(:post, %r{#{graph}/123456789/flows}).with(body: hash_including('clone_flow_id' => '501'))).to have_been_made
    end

    it 'refuses categories outside the Meta list without calling Meta' do
      post url, params: { name: 'Teste', categories: ['PROMO'] }, headers: auth, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(a_request(:post, %r{#{graph}/123456789/flows})).not_to have_been_made
    end

    it 'returns the current Flow JSON as text' do
      stub_meta(:get, '601/assets', body: { data: [{ asset_type: 'FLOW_JSON', download_url: 'https://cdn.example.test/601.json' }] })
      stub_request(:get, 'https://cdn.example.test/601.json').to_return(status: 200, body: { version: '7.3', screens: [] }.to_json)

      get "#{url}/#{draft.id}/flow_json", headers: auth, as: :json

      expect(JSON.parse(response.parsed_body['flow_json'])).to eq('version' => '7.3', 'screens' => [])
      expect(JSON.parse(draft.reload.flow_json)).to eq('version' => '7.3', 'screens' => [])
      expect(draft.flow_json_pending).to be(false)
    end

    it 'reads only the copy saved here for the Flow screen preview' do
      draft.update!(flow_json: '{"version":"7.3","screens":[{"id":"CADASTRO"}]}')

      get "#{url}/#{draft.id}/flow_json", params: { source: 'local' }, headers: auth

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq('flow_json' => draft.flow_json, 'pending' => false)
      expect(a_request(:any, graph)).not_to have_been_made
    end

    it 'answers without pages when nothing was saved here, without calling Meta' do
      get "#{url}/#{draft.id}/flow_json", params: { source: 'local' }, headers: auth

      expect(response.parsed_body).to eq('flow_json' => nil, 'pending' => false)
      expect(a_request(:any, graph)).not_to have_been_made
    end

    it 'tells the list which Flows have pages saved here and which were not sent' do
      draft.update!(flow_json: '{"version":"7.3","screens":[]}', flow_json_pending: true)

      get url, headers: auth, as: :json

      listed = response.parsed_body['payload'].index_by { |item| item['id'] }
      expect(listed[draft.id]).to include('has_local_pages' => true, 'pages_pending' => true)
      expect(listed[flow.id]).to include('has_local_pages' => false, 'pages_pending' => false)
      expect(listed[draft.id]).not_to have_key('flow_json')
    end

    it 'keeps a copy of the pages Meta accepted' do
      stub_meta(:post, '601/assets', body: { success: true, validation_errors: [] })
      stub_details('601', status: 'DRAFT')

      post "#{url}/#{draft.id}/upload_json", params: { flow_json: '{"version":"7.3","screens":[]}' }, headers: auth, as: :json

      expect(response.parsed_body).to include('has_local_pages' => true, 'pages_pending' => false)
      expect(JSON.parse(draft.reload.flow_json)).to eq('version' => '7.3', 'screens' => [])
      expect(Audited::Audit.find_by(auditable: draft, action: 'update').audited_changes).to include('fields' => ['flow_json'])
    end

    it 'uploads the Flow JSON and returns the errors with line and column' do
      error = { error: 'INVALID_PROPERTY_VALUE', error_type: 'FLOW_JSON_ERROR', message: 'Valor inválido', line_start: 5, line_end: 5,
                column_start: 9, column_end: 20, pointers: [{ line_start: 5, line_end: 5, column_start: 9, column_end: 20,
                                                              path: 'screens[0].layout.children[0].type' }] }
      upload = stub_meta(:post, '601/assets', body: { success: true, validation_errors: [error] })
      stub_details('601', status: 'DRAFT', errors: [error])

      post "#{url}/#{draft.id}/upload_json", params: { flow_json: '{"version":"7.3","screens":[]}' }, headers: auth, as: :json

      expect(response).to have_http_status(:ok)
      expect(upload).to have_been_requested
      expect(a_request(:post, %r{#{graph}/601/assets}).with do |request|
        request.headers['Content-Type'].start_with?('multipart/form-data') &&
          request.body.include?('filename="flow.json"') && request.body.include?('Content-Type: application/json') &&
          request.body.include?('FLOW_JSON') && request.body.include?('"version":"7.3"')
      end).to have_been_made
      returned = response.parsed_body['validation_errors'].first
      expect(returned).to include('line_start' => 5, 'column_start' => 9, 'message' => 'Valor inválido')
      expect(returned['pointers'].first['path']).to eq('screens[0].layout.children[0].type')
      expect(draft.reload.validation_errors.first['line_start']).to eq(5)
    end

    it 'catches invalid JSON before calling Meta' do
      post "#{url}/#{draft.id}/upload_json", params: { flow_json: "{\n  \"version\": \"7.3\",\n  screens\n}" }, headers: auth, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['details']).to be_present
      expect(a_request(:post, %r{#{graph}/601/assets})).not_to have_been_made
    end

    it 'does not change the JSON of a published Flow' do
      post "#{url}/#{flow.id}/upload_json", params: { flow_json: '{}' }, headers: auth, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
    end

    it 'publishes a draft' do
      publish = stub_meta(:post, '601/publish')
      stub_details('601', status: 'DRAFT', then_status: 'PUBLISHED')

      post "#{url}/#{draft.id}/publish", headers: auth, as: :json

      expect(publish).to have_been_requested
      expect(response.parsed_body['status']).to eq('PUBLISHED')
      expect(Audited::Audit.find_by(auditable: draft, action: 'update').audited_changes).to include('fields' => ['status'])
    end

    it 'refuses to publish when Meta reports validation errors' do
      publish = stub_meta(:post, '601/publish')
      stub_details('601', status: 'DRAFT', errors: [{ error: 'INVALID_PROPERTY_VALUE', message: 'Valor inválido', line_start: 3 }])

      post "#{url}/#{draft.id}/publish", headers: auth, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['error']).to include('1')
      expect(publish).not_to have_been_requested
      expect(draft.reload.status).to eq('DRAFT')
    end

    it 'refuses to publish with saved errors when Meta cannot be read' do
      draft.update!(validation_errors: [{ 'message' => 'Valor inválido', 'line_start' => 3 }])
      publish = stub_meta(:post, '601/publish')
      stub_meta(:get, '601\\?fields=', status: 500, body: { error: { message: 'Erro temporário' } })

      post "#{url}/#{draft.id}/publish", headers: auth, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(publish).not_to have_been_requested
    end

    it 'keeps the new status when reading the Flow back fails' do
      stub_meta(:post, '601/publish')
      stub_meta(:get, '601\\?fields=', status: 500, body: { error: { message: 'Erro temporário' } })

      post "#{url}/#{draft.id}/publish", headers: auth, as: :json

      expect(response).to have_http_status(:ok)
      expect(draft.reload.status).to eq('PUBLISHED')
    end

    it 'deprecates a published Flow' do
      deprecate = stub_meta(:post, '501/deprecate')
      stub_details('501', status: 'DEPRECATED')

      post "#{url}/#{flow.id}/deprecate", headers: auth, as: :json

      expect(deprecate).to have_been_requested
      expect(flow.reload.status).to eq('DEPRECATED')
    end

    it 'already knows the Flow is deprecated while it reads it again from Meta' do
      status_then = nil
      stub_meta(:post, '501/deprecate')
      allow(Whatsapp::Flows::SyncService).to receive(:new).and_wrap_original do |original, *args|
        status_then = flow.reload.status
        original.call(*args)
      end
      stub_details('501', status: 'DEPRECATED')
      post "#{url}/#{flow.id}/deprecate", headers: auth, as: :json

      expect(status_then).to eq('DEPRECATED')
    end

    it 'does not deprecate a draft' do
      post "#{url}/#{draft.id}/deprecate", headers: auth, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
    end

    it 'deletes a draft on Meta and here' do
      deleted = stub_meta(:delete, '601')

      delete "#{url}/#{draft.id}", headers: auth, as: :json

      expect(response).to have_http_status(:ok)
      expect(deleted).to have_been_requested
      expect(WhatsappFlow.exists?(draft.id)).to be(false)
    end

    it 'turns off the lead rules of a deleted draft and lists them' do
      on_rule = create(:crm_lead_rule, account: account, name: 'Leads do Flow', condition_type: 'whatsapp_flow', whatsapp_flow: draft)
      off_rule = create(:crm_lead_rule, account: account, name: 'Já desligada', condition_type: 'whatsapp_flow', whatsapp_flow: draft,
                                        active: false)
      stub_meta(:delete, '601')

      get url, headers: auth, as: :json
      listed = response.parsed_body['payload'].find { |item| item['id'] == draft.id }
      expect(listed['lead_rules'].pluck('name', 'active')).to eq([['Leads do Flow', true], ['Já desligada', false]])

      delete "#{url}/#{draft.id}", headers: auth, as: :json

      expect(response.parsed_body['deactivated_lead_rules']).to eq(['Leads do Flow'])
      expect(on_rule.reload).to have_attributes(active: false, whatsapp_flow_id: nil)
      expect(off_rule.reload).to have_attributes(active: false, whatsapp_flow_id: nil)
    end

    it 'keeps the lead rules on when Meta refuses the delete' do
      rule = create(:crm_lead_rule, account: account, condition_type: 'whatsapp_flow', whatsapp_flow: draft)
      stub_meta(:delete, '601', status: 400, body: { error: { message: 'Não foi possível apagar' } })

      delete "#{url}/#{draft.id}", headers: auth, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(rule.reload).to have_attributes(active: true, whatsapp_flow_id: draft.id)
    end

    context 'when Meta refuses the access token' do
      let(:expired) do
        { error: { message: 'Error validating access token: Session has expired', type: 'OAuthException', code: 190, error_subcode: 463 } }
      end
      let(:token_text) { I18n.t('whatsapp_meta_errors.token_expired', inbox: inbox.name) }

      before { channel.update!(provider_config: channel.provider_config.merge('source' => 'manual', 'app_secret' => 'secret')) }

      def expect_token_error
        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body).to include('error' => token_text, 'error_kind' => 'token', 'inbox_id' => inbox.id)
        expect(response.body).not_to include('Session has expired')
        expect(channel).to be_meta_token_rejected
        expect(channel).to be_reauthorization_required
      end

      it 'keeps the draft when the delete fails' do
        stub_meta(:delete, '601', status: 400, body: expired)

        delete "#{url}/#{draft.id}", headers: auth, as: :json

        expect_token_error
        expect(draft.reload.status).to eq('DRAFT')
      end

      it 'keeps the draft unpublished when the publish fails' do
        stub_details('601', status: 'DRAFT')
        stub_meta(:post, '601/publish', status: 400, body: expired)

        post "#{url}/#{draft.id}/publish", headers: auth, as: :json

        expect_token_error
        expect(draft.reload.status).to eq('DRAFT')
      end

      it 'keeps the saved JSON errors when the upload fails' do
        draft.update!(validation_errors: [{ 'message' => 'Antigo', 'line_start' => 2 }])
        stub_meta(:post, '601/assets', status: 400, body: expired)

        post "#{url}/#{draft.id}/upload_json", params: { flow_json: '{"version":"7.3","screens":[]}' }, headers: auth, as: :json

        expect_token_error
        expect(draft.reload).to have_attributes(status: 'DRAFT', validation_errors: [{ 'message' => 'Antigo', 'line_start' => 2 }])
      end

      it 'keeps the refused pages here, marked as not sent' do
        stub_meta(:post, '601/assets', status: 400, body: expired)
        pages = '{"version":"7.3","screens":[{"id":"CADASTRO","title":"Cadastro"}]}'

        post "#{url}/#{draft.id}/upload_json", params: { flow_json: pages }, headers: auth, as: :json

        expect_token_error
        expect(response.parsed_body['flow']).to include('id' => draft.id, 'has_local_pages' => true, 'pages_pending' => true)
        expect(draft.reload.flow_json_pending).to be(true)
        expect(JSON.parse(draft.flow_json)).to eq(JSON.parse(pages))
      end

      it 'shows the pages not sent from the copy here and holds the publish, without calling Meta' do
        pages = '{"version":"7.3","screens":[{"id":"CADASTRO","title":"Cadastro"}]}'
        draft.update!(flow_json: pages, flow_json_pending: true)
        publish = stub_meta(:post, '601/publish')

        get "#{url}/#{draft.id}/flow_json", headers: auth
        expect(response.parsed_body).to eq('flow_json' => pages, 'pending' => true)

        post "#{url}/#{draft.id}/publish", headers: auth, as: :json
        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body['error']).to eq(I18n.t('whatsapp_flows.errors.flow_pages_pending'))
        expect(publish).not_to have_been_requested
        expect(a_request(:any, graph)).not_to have_been_made
      end

      it 'clears the not-sent mark when Meta accepts the pages again' do
        draft.update!(flow_json: '{"version":"7.3","screens":[]}', flow_json_pending: true)
        stub_meta(:post, '601/assets', body: { success: true, validation_errors: [] })
        stub_details('601', status: 'DRAFT')

        post "#{url}/#{draft.id}/upload_json", params: { flow_json: '{"version":"7.3","screens":[]}' }, headers: auth, as: :json

        expect(response.parsed_body).to include('pages_pending' => false)
        expect(draft.reload.flow_json_pending).to be(false)
      end

      it 'sends the disconnect email only once' do
        stub_meta(:delete, '601', status: 400, body: expired)

        expect do
          2.times { delete "#{url}/#{draft.id}", headers: auth, as: :json }
        end.to have_enqueued_mail(AdministratorNotifications::ChannelNotificationsMailer, :whatsapp_disconnect).once
      end

      it 'clears the mark on the next call that works' do
        stub_meta(:delete, '601', status: 400, body: expired)
        delete "#{url}/#{draft.id}", headers: auth, as: :json
        expect(channel).to be_meta_token_rejected

        stub_meta(:delete, '601')
        delete "#{url}/#{draft.id}", headers: auth, as: :json

        expect(response).to have_http_status(:ok)
        expect(channel).not_to be_meta_token_rejected
        expect(channel).not_to be_reauthorization_required
      end
    end

    %w[PUBLISHED THROTTLED BLOCKED].each do |status|
      it "deprecates a #{status} Flow on Meta and hides it here" do
        flow.update!(status: status)
        deprecate = stub_meta(:post, '501/deprecate')
        rule = create(:crm_lead_rule, account: account, name: 'Leads do Flow', condition_type: 'whatsapp_flow', whatsapp_flow: flow)

        delete "#{url}/#{flow.id}?status=#{status}", headers: auth

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body['deactivated_lead_rules']).to eq(['Leads do Flow'])
        expect(deprecate).to have_been_requested.once
        expect(flow.reload).to have_attributes(status: 'DEPRECATED', removed_at: be_present)
        expect(rule.reload).to have_attributes(active: false, whatsapp_flow_id: nil)
      end
    end

    it 'hides a deprecated Flow without calling Meta' do
      flow.update!(status: 'DEPRECATED')

      delete "#{url}/#{flow.id}?status=DEPRECATED", headers: auth

      expect(response).to have_http_status(:ok)
      expect(a_request(:any, graph)).not_to have_been_made
      expect(flow.reload).to be_removed
    end

    it 'takes a deleted Flow out of every list' do
      flow.update!(status: 'DEPRECATED', removed_at: Time.current)

      get url, headers: auth
      expect(response.parsed_body['payload'].pluck('id')).to eq([draft.id])
      get "/api/v1/accounts/#{account.id}/whatsapp_flows", headers: auth
      expect(response.parsed_body['payload'].pluck('id')).to eq([draft.id])
      expect(response.parsed_body['inboxes'].first['synced_at']).to eq(flow.synced_at.to_i)
      get "/api/v1/accounts/#{account.id}/inboxes/#{inbox.id}", headers: auth
      expect(response.parsed_body['removed_whatsapp_flow_ids']).to eq(['501'])
      post "#{url}/#{flow.id}/deprecate", headers: auth
      expect(response).to have_http_status(:not_found)
    end

    it 'renews the copy of the inboxes kept in the browser' do
      flow.update!(status: 'DEPRECATED')
      allow(Redis::Alfred).to receive(:setex).and_call_original

      delete "#{url}/#{flow.id}?status=DEPRECATED", headers: auth

      expect(Redis::Alfred).to have_received(:setex).with(a_string_matching(/#{account.id}.*inbox/), anything, anything)
    end

    it 'changes nothing when Meta refuses to deprecate' do
      rule = create(:crm_lead_rule, account: account, condition_type: 'whatsapp_flow', whatsapp_flow: flow)
      stub_meta(:post, '501/deprecate', status: 400, body: { error: { message: 'Recusado' } })
      stub_details('501', status: 'PUBLISHED')

      delete "#{url}/#{flow.id}?status=PUBLISHED", headers: auth

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['error']).to be_present
      expect(flow.reload).to have_attributes(status: 'PUBLISHED', removed_at: nil)
      expect(rule.reload).to have_attributes(active: true, whatsapp_flow_id: flow.id)
    end

    it 'hides the Flow when Meta refuses because it is already deprecated there' do
      stub_meta(:post, '501/deprecate', status: 400, body: { error: { message: 'Recusado' } })
      stub_details('501', status: 'DEPRECATED')

      delete "#{url}/#{flow.id}?status=PUBLISHED", headers: auth

      expect(response).to have_http_status(:ok)
      expect(flow.reload).to have_attributes(status: 'DEPRECATED', removed_at: be_present)
    end

    it 'does nothing when the Flow is no longer in the confirmed status' do
      ['', '?status=DRAFT', '?status=DEPRECATED'].each do |query|
        delete "#{url}/#{flow.id}#{query}", headers: auth

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body).to include('error' => I18n.t('whatsapp_flows.errors.flow_status_changed'), 'error_kind' => 'status_changed')
        expect(response.parsed_body['flow']).to include('id' => flow.id, 'status' => 'PUBLISHED')
      end
      expect(a_request(:any, graph)).not_to have_been_made
      expect(flow.reload).not_to be_removed
    end

    it 'keeps every action for administrators' do
      create(:inbox_member, inbox: inbox, user: agent)
      agent_auth = agent.create_new_auth_token

      post url, params: { name: 'X', categories: ['OTHER'] }, headers: agent_auth, as: :json
      expect(response).to have_http_status(:unauthorized)
      post "#{url}/#{draft.id}/publish", headers: agent_auth, as: :json
      expect(response).to have_http_status(:unauthorized)
      delete "#{url}/#{draft.id}", headers: agent_auth, as: :json
      expect(response).to have_http_status(:unauthorized)
      delete "#{url}/#{flow.id}?status=PUBLISHED", headers: agent_auth
      expect(response).to have_http_status(:unauthorized)
      expect(flow.reload).not_to be_removed
    end
  end
end

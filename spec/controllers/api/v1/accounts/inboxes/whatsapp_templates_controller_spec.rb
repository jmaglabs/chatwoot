require 'rails_helper'

# Meta is simulated with WebMock: no real template is sent.
RSpec.describe 'Inbox WhatsApp templates API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:channel) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
  end
  let(:inbox) { channel.inbox }
  let(:url) { "/api/v1/accounts/#{account.id}/inboxes/#{inbox.id}/whatsapp_templates" }
  let(:graph) { 'https://graph.facebook.com/v22.0' }
  let(:json) { { 'Content-Type' => 'application/json' } }
  let(:form) do
    { name: 'teste_permissao', language: 'pt_BR', category: 'UTILITY',
      body: { text: 'Olá {{1}}, podemos ligar para você?', examples: ['Ana'] }, call_permission: true }
  end

  before { channel.update_columns(message_templates: []) } # rubocop:disable Rails/SkipsModelValidations

  describe 'POST create' do
    it 'sends the template to Meta, shows it at once as in review and asks for a sync', :aggregate_failures do
      request = stub_request(:post, "#{graph}/123456789/message_templates")
                .with(headers: { 'Authorization' => 'Bearer test_key' }) do |sent|
                  body = JSON.parse(sent.body)
                  body.values_at('name', 'category') == %w[teste_permissao UTILITY] &&
                    body['components'].pluck('type') == %w[BODY call_permission_request]
                end
                .to_return(status: 200, headers: json, body: { id: '901', status: 'PENDING', category: 'UTILITY' }.to_json)

      expect { post url, params: { template: form }, headers: admin.create_new_auth_token, as: :json }
        .to have_enqueued_job(Channels::Whatsapp::TemplatesSyncJob).with(channel)

      expect(request).to have_been_requested
      expect(response).to have_http_status(:ok)
      stored = channel.reload.message_templates.last
      expect(stored).to include('id' => '901', 'name' => 'teste_permissao', 'status' => 'PENDING', 'language' => 'pt_BR')
      expect(stored['components'].last).to eq('type' => 'call_permission_request')
    end

    it 'refuses a form that breaks a rule without calling Meta', :aggregate_failures do
      post url, params: { template: form.merge(name: 'Nome Errado') }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['errors']).to eq([{ 'field' => 'name', 'message' => I18n.t('whatsapp_templates.errors.name_format') }])
      expect(a_request(:any, /graph.facebook.com/)).not_to have_been_made
    end

    it 'uploads the header sample and sends its handle', :aggregate_failures do
      channel.update!(provider_config: channel.provider_config.merge('source' => 'embedded_signup'))
      allow(GlobalConfigService).to receive(:load).and_call_original
      allow(GlobalConfigService).to receive(:load).with('WHATSAPP_APP_ID', '').and_return('777')
      stub_request(:post, "#{graph}/777/uploads").with(query: hash_including('file_type' => 'image/png'))
                                                 .to_return(status: 200, headers: json, body: { id: 'upload:abc' }.to_json)
      upload = stub_request(:post, "#{graph}/upload:abc").with(headers: { 'Authorization' => 'OAuth test_key', 'file_offset' => '0' })
                                                         .to_return(status: 200, headers: json, body: { h: '4::handle' }.to_json)
      create_request = stub_request(:post, "#{graph}/123456789/message_templates")
                       .with do |sent|
                         JSON.parse(sent.body)['components'].first ==
                           { 'type' => 'HEADER', 'format' => 'IMAGE', 'example' => { 'header_handle' => ['4::handle'] } }
                       end
                       .to_return(status: 200, headers: json, body: { id: '902', status: 'PENDING' }.to_json)
      image_form = form.except(:call_permission).merge(header: { format: 'IMAGE' })

      post url, params: { template: image_form.to_json, header_sample: fixture_file_upload(Rails.root.join('spec/assets/avatar.png'), 'image/png') },
                headers: admin.create_new_auth_token

      expect(response).to have_http_status(:ok)
      expect([upload, create_request]).to all(have_been_requested)
      expect(channel.reload.message_templates.last['components'].first).to eq('type' => 'HEADER', 'format' => 'IMAGE')
    end

    it 'refuses a sample of the wrong type before sending anything' do
      post url, params: { template: form.except(:call_permission).merge(header: { format: 'VIDEO' }).to_json,
                          header_sample: fixture_file_upload(Rails.root.join('spec/assets/avatar.png'), 'image/png') },
                headers: admin.create_new_auth_token

      expect(response.parsed_body['error']).to eq(I18n.t('whatsapp_templates.errors.sample_type_video'))
      expect(a_request(:any, /graph.facebook.com/)).not_to have_been_made
    end

    describe 'authentication' do
      let(:code_form) { { name: 'codigo', language: 'pt_BR', category: 'AUTHENTICATION', footer: { code_expiration_minutes: 1 } } }
      let(:approved) do
        { 'id' => '903', 'name' => 'codigo', 'language' => 'pt_BR', 'category' => 'AUTHENTICATION', 'status' => 'APPROVED',
          'components' => [{ 'type' => 'BODY', 'add_security_recommendation' => true }] }
      end

      it 'creates through the endpoint that never replaces a template', :aggregate_failures do
        creation = stub_request(:post, "#{graph}/123456789/message_templates")
                   .with(body: hash_including('language' => 'pt_BR', 'category' => 'AUTHENTICATION'))
                   .to_return(status: 200, headers: json, body: { id: '903', status: 'PENDING', category: 'AUTHENTICATION' }.to_json)

        post url, params: { template: code_form }, headers: admin.create_new_auth_token, as: :json

        expect(creation).to have_been_requested
        expect(a_request(:post, /upsert_message_templates/)).not_to have_been_made
        expect(channel.reload.message_templates.last).to include('id' => '903', 'category' => 'AUTHENTICATION')
      end

      it 'refuses a name already used in this language without calling Meta', :aggregate_failures do
        channel.update_columns(message_templates: [approved]) # rubocop:disable Rails/SkipsModelValidations

        post url, params: { template: code_form }, headers: admin.create_new_auth_token, as: :json

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body['errors'])
          .to eq([{ 'field' => 'name', 'message' => I18n.t('whatsapp_templates.errors.duplicate_name') }])
        expect(a_request(:any, /graph.facebook.com/)).not_to have_been_made
        expect(channel.reload.message_templates).to eq([approved])
      end

      it 'accepts the same name in another language' do
        channel.update_columns(message_templates: [approved]) # rubocop:disable Rails/SkipsModelValidations
        stub_request(:post, "#{graph}/123456789/message_templates")
          .to_return(status: 200, headers: json, body: { id: '904', status: 'PENDING' }.to_json)

        post url, params: { template: code_form.merge(language: 'en_US') }, headers: admin.create_new_auth_token, as: :json

        expect(channel.reload.message_templates.pluck('id', 'language')).to eq([%w[903 pt_BR], %w[904 en_US]])
      end
    end

    it 'refuses a marketing or utility name already used in this language without calling Meta', :aggregate_failures do
      channel.update_columns(message_templates: [{ 'id' => '901', 'name' => 'teste_permissao', 'language' => 'pt_BR' }]) # rubocop:disable Rails/SkipsModelValidations

      post url, params: { template: form }, headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body['error']).to eq(I18n.t('whatsapp_templates.errors.duplicate_name'))
      expect(a_request(:any, /graph.facebook.com/)).not_to have_been_made
    end

    it 'refuses a template that is not a form', :aggregate_failures do
      [['x'], 'x', nil].each do |template|
        post url, params: { template: template }, headers: admin.create_new_auth_token, as: :json
        expect(response).to have_http_status(:unprocessable_entity)
      end
    end

    it "shows Meta's reason in our words and keeps the raw text out", :aggregate_failures do
      stub_request(:post, "#{graph}/123456789/message_templates")
        .to_return(status: 400, headers: json, body: {
          error: { message: 'Invalid parameter', code: 100, error_subcode: 2_388_024, error_user_msg: 'Content in this language already exists' }
        }.to_json)

      post url, params: { template: form }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['error']).to eq(I18n.t('whatsapp_templates.errors.duplicate_name'))
      expect(channel.reload.message_templates).to eq([])
    end

    it 'passes on the reason Meta writes for people when it refuses a field' do
      stub_request(:post, "#{graph}/123456789/message_templates")
        .to_return(status: 400, headers: json,
                   body: { error: { message: 'Invalid parameter', code: 100, error_user_msg: 'Body has too many variables' } }.to_json)

      post url, params: { template: form }, headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body['error']).to eq(I18n.t('whatsapp_templates.errors.refused_with_reason', reason: 'Body has too many variables'))
    end

    it 'is for administrators only' do
      post url, params: { template: form }, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
    end

    it 'is for WhatsApp Cloud inboxes only' do
      other = create(:channel_whatsapp, account: account, provider: 'default', sync_templates: false, validate_provider_config: false)

      post "/api/v1/accounts/#{account.id}/inboxes/#{other.inbox.id}/whatsapp_templates", params: { template: form },
                                                                                          headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body['error']).to eq(I18n.t('whatsapp_templates.errors.not_cloud_inbox'))
    end
  end

  describe 'PATCH update' do
    let(:stored) do
      { 'id' => '901', 'name' => 'teste_permissao', 'language' => 'pt_BR', 'category' => 'UTILITY', 'status' => 'REJECTED',
        'rejected_reason' => 'INVALID_FORMAT', 'components' => [{ 'type' => 'BODY', 'text' => 'Velho' }] }
    end

    before { channel.update_columns(message_templates: [stored]) } # rubocop:disable Rails/SkipsModelValidations

    it 'sends the new components and puts the template back in review', :aggregate_failures do
      edit = stub_request(:post, "#{graph}/901")
             .with do |sent|
               body = JSON.parse(sent.body)
               body['category'] == 'MARKETING' && body['components'].pluck('type') == %w[BODY call_permission_request]
             end
             .to_return(status: 200, headers: json, body: { success: true }.to_json)

      patch "#{url}/901", params: { template: form.merge(category: 'MARKETING') }, headers: admin.create_new_auth_token, as: :json

      expect(edit).to have_been_requested
      template = channel.reload.message_templates.first
      expect(template).to include('status' => 'PENDING', 'category' => 'MARKETING', 'name' => 'teste_permissao')
      expect(template).not_to have_key('rejected_reason')
    end

    it 'does not send the category of an approved template and refuses a new one', :aggregate_failures do
      channel.update_columns(message_templates: [stored.merge('status' => 'APPROVED')]) # rubocop:disable Rails/SkipsModelValidations
      edit = stub_request(:post, "#{graph}/901").with { |request| JSON.parse(request.body).keys == ['components'] }
                                                .to_return(status: 200, headers: json, body: { success: true }.to_json)

      patch "#{url}/901", params: { template: form.merge(category: 'MARKETING') }, headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body['error']).to eq(I18n.t('whatsapp_templates.errors.category_locked'))

      patch "#{url}/901", params: { template: form.except(:category) }, headers: admin.create_new_auth_token, as: :json
      expect(edit).to have_been_requested
    end

    it 'refuses templates Meta does not let edit' do
      channel.update_columns(message_templates: [stored.merge('status' => 'PENDING')]) # rubocop:disable Rails/SkipsModelValidations

      patch "#{url}/901", params: { template: form }, headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body['error']).to eq(I18n.t('whatsapp_templates.errors.not_editable'))
    end

    it 'edits an authentication template through upsert', :aggregate_failures do
      code = stored.merge('name' => 'codigo', 'category' => 'AUTHENTICATION', 'status' => 'APPROVED',
                          'components' => [{ 'type' => 'BODY' }, { 'type' => 'BUTTONS', 'buttons' => [
                            { 'type' => 'URL', 'url' => 'https://www.whatsapp.com/otp/code/?otp_type=COPY_CODE&code=otp{{1}}' }
                          ] }])
      channel.update_columns(message_templates: [code]) # rubocop:disable Rails/SkipsModelValidations
      upsert = stub_request(:post, "#{graph}/123456789/upsert_message_templates")
               .with(body: hash_including('name' => 'codigo', 'languages' => ['pt_BR']))
               .to_return(status: 200, headers: json, body: { data: [{ id: '901', status: 'PENDING', language: 'pt_BR' }] }.to_json)

      patch "#{url}/901", params: { template: { category: 'AUTHENTICATION', footer: { code_expiration_minutes: 5 } } },
                          headers: admin.create_new_auth_token, as: :json

      expect(upsert).to have_been_requested
      expect(channel.reload.message_templates.first['components']).to include('type' => 'FOOTER', 'code_expiration_minutes' => 5)
      expect(Audited::Audit.where(auditable: inbox, user: admin).last)
        .to have_attributes(action: 'template_update', audited_changes: { 'template_name' => 'codigo', 'language' => 'pt_BR' })
    end

    it 'refuses a template with parts the form does not have, so nothing is lost', :aggregate_failures do
      unsupported = [
        { 'components' => [{ 'type' => 'BODY', 'text' => 'Oi' }, { 'type' => 'CAROUSEL', 'cards' => [] }] },
        { 'components' => [{ 'type' => 'BODY', 'text' => 'Oi' }, { 'type' => 'BUTTONS', 'buttons' => [{ 'type' => 'FLOW' }] }] },
        { 'components' => [{ 'type' => 'HEADER', 'format' => 'LOCATION' }] },
        { 'parameter_format' => 'NAMED' }
      ]
      unsupported.each do |parts|
        channel.update_columns(message_templates: [stored.merge(parts)]) # rubocop:disable Rails/SkipsModelValidations
        patch "#{url}/901", params: { template: form }, headers: admin.create_new_auth_token, as: :json
        expect(response.parsed_body['error']).to eq(I18n.t('whatsapp_templates.errors.not_supported'))
      end
      expect(a_request(:any, /graph.facebook.com/)).not_to have_been_made
    end
  end

  describe 'DELETE destroy' do
    before do
      channel.update_columns(message_templates: [{ 'id' => '901', 'name' => 'teste_permissao', 'language' => 'pt_BR', 'status' => 'APPROVED' }, # rubocop:disable Rails/SkipsModelValidations
                                                 { 'id' => '902', 'name' => 'outro', 'language' => 'pt_BR', 'status' => 'APPROVED' }])
    end

    it 'deletes only this template at Meta and here', :aggregate_failures do
      removal = stub_request(:delete, "#{graph}/123456789/message_templates")
                .with(query: { name: 'teste_permissao', hsm_id: '901' })
                .to_return(status: 200, headers: json, body: { success: true }.to_json)

      delete "#{url}/901", headers: admin.create_new_auth_token, as: :json

      expect(removal).to have_been_requested
      expect(response).to have_http_status(:ok)
      expect(channel.reload.message_templates.pluck('id')).to eq(['902'])
      expect(Audited::Audit.where(auditable: inbox, user: admin).last)
        .to have_attributes(action: 'template_destroy', audited_changes: { 'template_name' => 'teste_permissao', 'language' => 'pt_BR' })
    end

    it 'removes it too from the other inboxes of the same WhatsApp Business Account', :aggregate_failures do
      stub_request(:delete, %r{/123456789/message_templates}).to_return(status: 200, headers: json, body: { success: true }.to_json)
      sibling = create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
      outsider = create(:channel_whatsapp, account: create(:account), provider: 'whatsapp_cloud', sync_templates: false,
                                           validate_provider_config: false)
      [sibling, outsider].each { |item| item.update_columns(message_templates: channel.message_templates) } # rubocop:disable Rails/SkipsModelValidations

      delete "#{url}/901", headers: admin.create_new_auth_token, as: :json

      expect(sibling.reload.message_templates.pluck('id')).to eq(['902'])
      expect(outsider.reload.message_templates.pluck('id')).to eq(%w[901 902])
    end

    it 'keeps the template when Meta refuses', :aggregate_failures do
      stub_request(:delete, %r{/123456789/message_templates})
        .to_return(status: 400, headers: json, body: { error: { message: 'Session has expired', code: 190, error_subcode: 463 } }.to_json)

      delete "#{url}/901", headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body).to include('error_kind' => 'token', 'inbox_id' => inbox.id)
      expect(response.body).not_to include('Session has expired')
      expect(channel.reload.message_templates.size).to eq(2)
      expect(Audited::Audit.where(auditable: inbox, action: 'template_destroy')).to be_empty
    end

    it 'answers not found for a template the inbox does not have' do
      delete "#{url}/999", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
    end
  end
end

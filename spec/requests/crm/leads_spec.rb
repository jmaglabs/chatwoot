require 'rails_helper'

RSpec.describe 'Lead source public address', type: :request do
  let(:account) { create(:account) }
  let(:funnel) { create(:crm_funnel, :with_stages, account: account) }
  let!(:source) { create(:crm_lead_source, :active, :legacy, account: account) }
  let(:path) { "/crm/leads/#{source.token}" }

  before do
    create(:crm_lead_rule, account: account, condition_type: 'lead_source', lead_source: source, funnel: funnel, stage: funnel.stages.second)
  end

  describe 'POST /crm/leads/:token' do
    it 'creates the lead from JSON and answers 201 { ok: true }' do
      expect do
        post path, params: { name: 'Maria Souza', email: 'maria@example.com' }.to_json,
                   headers: { 'CONTENT_TYPE' => 'application/json' }
      end.to change(CrmTask, :count).by(1)

      expect(response).to have_http_status(:created)
      expect(response.parsed_body).to eq('ok' => true)
      expect(CrmTask.last).to have_attributes(funnel_id: funnel.id, stage_id: funnel.stages.second.id, title: 'Lead: Maria Souza')
    end

    it 'accepts url-encoded HTML forms' do
      post path, params: { nome: 'João', telefone: '(11) 98765-4321' }

      expect(response).to have_http_status(:created)
      expect(Contact.find_by(account_id: account.id, phone_number: '+5511987654321').name).to eq('João')
    end

    it 'accepts JSON sent as text/plain (browser beacons)' do
      post path, params: { email: 'beacon@example.com' }.to_json, headers: { 'CONTENT_TYPE' => 'text/plain;charset=UTF-8' }

      expect(response).to have_http_status(:created)
      expect(Contact.find_by(account_id: account.id, email: 'beacon@example.com')).to be_present
    end

    it 'accepts multipart forms and ignores files' do
      file = Rack::Test::UploadedFile.new(StringIO.new('conteúdo'), 'text/plain', original_filename: 'cv.txt')

      post path, params: { nome: 'Ana', email: 'ana@example.com', anexo: file }

      expect(response).to have_http_status(:created)
      expect(CrmLeadSourceEvent.last.payload_excerpt.keys).to contain_exactly('nome', 'email')
    end

    it 'answers 404 with no body for an unknown token' do
      post '/crm/leads/abcdefghijklmnopqrstuvwxyz123456', params: { nome: 'Ana' }

      expect(response).to have_http_status(:not_found)
      expect(response.body).to be_empty
    end

    it 'answers 404 for a source that is switched off, creating nothing' do
      source.update!(active: false)

      expect { post path, params: { nome: 'Ana' } }.not_to change(CrmLeadSourceEvent, :count)

      expect(response).to have_http_status(:not_found)
      expect(response.body).to be_empty
    end

    it 'stops answering on the old address after a new one is generated' do
      old_path = path
      source.regenerate_token!

      post old_path, params: { nome: 'Ana' }

      expect(response).to have_http_status(:not_found)
    end

    it 'answers 422 with a message when the lead has no name, e-mail or phone' do
      post path, params: { mensagem: 'Oi' }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to eq('ok' => false, 'error' => 'missing_contact_data', 'fields' => [],
                                         'message' => 'The lead needs a name, an email or a phone.')
      expect(CrmLeadSourceEvent.last).to have_attributes(status: 'rejected', error_code: 'missing_contact_data')
    end

    context 'with the form fields of a new source' do
      let!(:strict) do
        create(:crm_lead_source, :active, account: account,
                                          form_fields: [{ key: 'empresa', kind: 'custom', label: 'Empresa', type: 'text',
                                                          enabled: true, required: true }])
      end

      it 'names the missing required fields, in the account language' do
        account.update!(locale: 'pt_BR')

        post "/crm/leads/#{strict.token}", params: { email: 'ana@example.com' }

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body).to eq('ok' => false, 'error' => 'missing_required_fields', 'fields' => %w[nome empresa],
                                           'message' => 'Faltam campos obrigatórios: nome, empresa.')
        expect(CrmLeadSourceEvent.last).to have_attributes(error_code: 'missing_required_fields', error_fields: %w[nome empresa])
      end

      it 'answers in English for other accounts' do
        post "/crm/leads/#{strict.token}", params: { nome: 'Ana', empresa: 'Acme' }

        expect(response.parsed_body).to include('fields' => ['email or telefone'],
                                                'message' => 'Required fields are missing: email or telefone.')
      end

      it 'creates the lead when every required field is there' do
        post "/crm/leads/#{strict.token}", params: { nome: 'Ana', telefone: '11987654321', empresa: 'Acme' }

        expect(response).to have_http_status(:created)
        expect(response.parsed_body).to eq('ok' => true)
        expect(Contact.find_by(account_id: account.id, phone_number: '+5511987654321').custom_attributes).to eq('empresa' => 'Acme')
      end
    end

    it 'answers 422 for JSON it cannot read' do
      post path, params: '{"nome": ', headers: { 'CONTENT_TYPE' => 'application/json' }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to eq('ok' => false)
      expect(CrmLeadSourceEvent.last).to have_attributes(status: 'rejected', error_code: 'invalid_payload')
    end

    it 'answers 422 for a JSON list' do
      post path, params: [{ nome: 'Ana' }].to_json, headers: { 'CONTENT_TYPE' => 'application/json' }

      expect(response).to have_http_status(:unprocessable_entity)
    end

    it 'answers 413 for bodies over 64 KB' do
      expect do
        post path, params: { nome: 'Ana', mensagem: 'a' * 70.kilobytes }.to_json, headers: { 'CONTENT_TYPE' => 'application/json' }
      end.not_to change(CrmTask, :count)

      expect(response).to have_http_status(413)
    end

    it 'does not answer GET' do
      get path

      expect(response).to have_http_status(:not_found)
    end

    # Production logs at info. At debug Rails would also print the SQL of the
    # contact (as for any contact); only the parse error is checked there.
    context 'when logging' do
      let(:log) { StringIO.new }
      let(:capture) { ActiveSupport::Logger.new(log).tap { |logger| logger.level = :info } }

      around do |example|
        Rails.logger.broadcast_to(capture)
        example.run
      ensure
        Rails.logger.stop_broadcasting_to(capture)
      end

      # (Chatwoot core still logs the e-mail when it queues the Gravatar job of
      # any new contact.)
      it 'masks accepted and unknown credentials before request logging' do
        invalid = 'InvalidMarker1234567890123456'
        post path, params: { nome: 'SensitiveMarker' }
        expect(response).to have_http_status(:created)
        expect(request.path).to eq(LeadIntakePath::MASK)
        post "/crm/leads/#{invalid}", params: { nome: 'SensitiveMarker' }
        expect(response).to have_http_status(:not_found)
        expect(request.filtered_path).to eq(LeadIntakePath::MASK)
        expect(log.string).to include('Crm::LeadsController')
        [invalid, source.token, 'SensitiveMarker'].each { |marker| expect(log.string).not_to include(marker) }
      end

      it 'keeps the token throttle distinct and the blocked log masked' do
        env = Rack::MockRequest.env_for(path, method: 'POST', params: { nome: 'SensitiveMarker' })
        env['action_dispatch.remote_ip'] = '203.0.113.7'
        handler = lambda do |masked|
          req = Rack::Attack::Request.new(masked)
          key = Rack::Attack.throttles.fetch('crm/leads/token').block.call(req)
          expect(key).to eq(Digest::SHA256.hexdigest(source.token))
          ActiveSupport::Notifications.instrument('throttle.rack_attack', request: req)
          [429, {}, []]
        end
        expect(LeadIntakePath.new(handler).call(env).first).to eq(429)
        expect(log.string).to include('[Rack::Attack][Blocked]', LeadIntakePath::MASK)
        expect(log.string).not_to include(source.token)
        expect(log.string).not_to include('SensitiveMarker')
      end

      it 'does not write the lead fields to the log' do
        post path, params: { nome: 'Nome Secreto', telefone: '11987654321' }.to_json,
                   headers: { 'CONTENT_TYPE' => 'application/json' }

        expect(response).to have_http_status(:created)
        expect(log.string).to include('Crm::LeadsController')
        expect(log.string).not_to include('Nome Secreto')
        expect(log.string).not_to include('987654321')
        expect(log.string.lines.grep(/Parameters:/).join).not_to include('nome')
      end

      it 'does not write a body it cannot read to the log, even at debug level' do
        capture.level = :debug
        post path, params: '{"email": "secreto@example.com", ', headers: { 'CONTENT_TYPE' => 'application/json' }

        expect(response).to have_http_status(:unprocessable_entity)
        expect(log.string).not_to include('secreto@example.com')
      end

      it 'does not write form fields to the log' do
        post path, params: { nome: 'Nome Secreto', telefone: '11987654321' }

        expect(response).to have_http_status(:created)
        expect(log.string).not_to include('Nome Secreto')
        expect(log.string).not_to include('987654321')
      end
    end

    it 'allows posts from any website (CORS)' do
      options path, headers: { 'Origin' => 'https://site.example.com', 'Access-Control-Request-Method' => 'POST' }

      expect(response.headers['Access-Control-Allow-Origin']).to eq('*')
      expect(response.headers['Access-Control-Allow-Methods']).to include('POST')
    end
  end
end

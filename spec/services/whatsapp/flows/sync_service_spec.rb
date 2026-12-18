require 'rails_helper'

RSpec.describe Whatsapp::Flows::SyncService do
  let(:channel) do
    create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
  end
  let(:inbox) { channel.inbox }
  let(:graph) { 'https://graph.facebook.com/v22.0' }
  let(:flow_json) do
    { 'screens' => [{ 'id' => 'WELCOME', 'title' => 'Oi', 'layout' => { 'children' => [{ 'name' => 'email', 'label' => 'E-mail' }] } }] }
  end

  before do
    stub_request(:get, %r{#{graph}/123456789/flows})
      .with(headers: { 'Authorization' => 'Bearer test_key' })
      .to_return(status: 200, headers: { 'Content-Type' => 'application/json' }, body: {
        data: [
          { id: '501', name: 'Cadastro', status: 'PUBLISHED', categories: ['SIGN_UP'], validation_errors: [], json_version: '7.3' },
          { id: '502', name: 'Pesquisa', status: 'DRAFT', categories: ['SURVEY'], validation_errors: [{ error: 'X', message: 'Falta tela' }] }
        ],
        paging: { cursors: { before: 'a', after: 'b' } }
      }.to_json)
    assets = { data: [{ asset_type: 'FLOW_JSON', download_url: 'https://cdn.example.test/501.json' }] }
    stub_request(:get, "#{graph}/501/assets").to_return(status: 200, headers: { 'Content-Type' => 'application/json' }, body: assets.to_json)
    stub_request(:get, "#{graph}/502/assets").to_return(status: 200, headers: { 'Content-Type' => 'application/json' }, body: { data: [] }.to_json)
    stub_request(:get, 'https://cdn.example.test/501.json').to_return(status: 200, body: flow_json.to_json)
  end

  it 'copies the Flows of the WABA with screens and labels' do
    flows = described_class.new(inbox).perform

    expect(flows.map(&:name)).to eq(%w[Cadastro Pesquisa])
    cadastro = flows.first
    expect(cadastro).to have_attributes(flow_id: '501', status: 'PUBLISHED', categories: ['SIGN_UP'], json_version: '7.3',
                                        account_id: inbox.account_id, screens: [{ 'id' => 'WELCOME', 'title' => 'Oi' }],
                                        field_labels: { 'email' => 'E-mail' })
    expect(flows.last.validation_errors).to eq([{ 'error' => 'X', 'message' => 'Falta tela' }])
  end

  it 'keeps the settings and removes Flows Meta no longer lists' do
    kept = create(:whatsapp_flow, inbox: inbox, flow_id: '501', name: 'Velho', contact_mapping: { 'email' => 'email' })
    gone = create(:whatsapp_flow, inbox: inbox, flow_id: '400')

    described_class.new(inbox).perform

    expect(kept.reload).to have_attributes(name: 'Cadastro', contact_mapping: { 'email' => 'email' })
    expect(WhatsappFlow.exists?(gone.id)).to be(false)
  end

  it 'leaves the Flows deleted in Chatwoot hidden and as they were' do
    listed = create(:whatsapp_flow, inbox: inbox, flow_id: '501', name: 'Velho', status: 'DEPRECATED', removed_at: 1.day.ago)
    unlisted = create(:whatsapp_flow, inbox: inbox, flow_id: '400', status: 'DEPRECATED', removed_at: 1.day.ago)

    flows = described_class.new(inbox).perform

    expect(flows.map(&:flow_id)).to eq(['502'])
    expect(listed.reload).to have_attributes(name: 'Velho', status: 'DEPRECATED', removed_at: be_present, synced_at: be_present)
    expect(unlisted.reload).to be_removed
  end

  it 'reports a refused token in our words and marks the inbox' do
    error = { error: { message: 'Error validating access token: Session has expired', type: 'OAuthException', code: 190, error_subcode: 463 } }
    stub_request(:get, %r{#{graph}/123456789/flows}).to_return(status: 400, headers: { 'Content-Type' => 'application/json' }, body: error.to_json)

    expect { described_class.new(inbox).perform }.to raise_error(Whatsapp::Flows::ApiClient::Error) do |raised|
      expect(raised.message).to eq(I18n.t('whatsapp_meta_errors.token_expired_embedded', inbox: inbox.name))
      expect(raised.kind).to eq(:token)
    end
    expect(channel).to be_meta_token_rejected
  end

  it 'clears the refused-token mark when Meta answers again' do
    channel.meta_token_rejected!

    described_class.new(inbox).perform

    expect(channel).not_to be_meta_token_rejected
    expect(channel).not_to be_reauthorization_required
  end

  it 'still copies the Flow when the Flow JSON download times out' do
    stub_request(:get, 'https://cdn.example.test/501.json').to_timeout

    flows = described_class.new(inbox).perform

    expect(flows.map(&:flow_id)).to eq(%w[501 502])
    expect(flows.first.screens).to eq([])
  end

  it 'keeps the line, column and path of each validation error' do
    error = { 'error' => 'INVALID_PROPERTY', 'message' => 'Valor inválido', 'line_start' => 4, 'column_start' => 7, 'extra' => 'x',
              'pointers' => [{ 'line_start' => 4, 'column_start' => 7, 'path' => 'screens[0].id', 'other' => 1 }] }

    expect(described_class.validation_errors([error, 'bad'])).to eq(
      [{ 'error' => 'INVALID_PROPERTY', 'message' => 'Valor inválido', 'line_start' => 4, 'column_start' => 7,
         'pointers' => [{ 'line_start' => 4, 'column_start' => 7, 'path' => 'screens[0].id' }] }]
    )
  end
end

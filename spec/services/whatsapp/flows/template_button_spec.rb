require 'rails_helper'

RSpec.describe Whatsapp::Flows::TemplateButton do
  let(:channel) do
    create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
  end
  let(:template) do
    { 'name' => 'cadastro_flow', 'language' => 'pt_BR', 'status' => 'APPROVED', 'category' => 'MARKETING',
      'components' => [
        { 'type' => 'BODY', 'text' => 'Faça seu cadastro' },
        { 'type' => 'BUTTONS', 'buttons' => [
          { 'type' => 'URL', 'text' => 'Site', 'url' => 'https://example.test' },
          { 'type' => 'FLOW', 'text' => 'Abrir cadastro', 'flow_id' => '501', 'flow_action' => 'NAVIGATE', 'navigate_screen' => 'WELCOME' }
        ] }
      ] }
  end
  let(:conversation) { create(:conversation, inbox: channel.inbox, account: channel.account) }
  let(:message) { create(:message, conversation: conversation, inbox: channel.inbox, account: channel.account, message_type: :outgoing) }

  it 'adds the flow button with a token and records the Flow on the message' do
    flow = create(:whatsapp_flow, inbox: channel.inbox, flow_id: '501', name: 'Cadastro')

    components = described_class.new(channel: channel, template: template, message: message).components

    token = message.reload.content_attributes['whatsapp_flow']['flow_token']
    expect(token).to start_with('cwflow.501.')
    expect(components).to eq([{ type: 'button', sub_type: 'flow', index: '1',
                                parameters: [{ type: 'action', action: { flow_token: token } }] }])
    expect(message.content_attributes['whatsapp_flow']).to include('whatsapp_flow_id' => flow.id, 'name' => 'Cadastro',
                                                                   'screen' => 'WELCOME', 'via' => 'template')
  end

  it 'adds nothing for templates without a Flow button or without a message' do
    plain = template.merge('components' => [template['components'].first])

    expect(described_class.new(channel: channel, template: plain, message: message).components).to eq([])
    expect(described_class.new(channel: channel, template: template, message: nil).components).to eq([])
  end

  it 'goes through the template processor' do
    channel.update!(message_templates: [template])
    params = { 'name' => 'cadastro_flow', 'language' => 'pt_BR', 'processed_params' => {} }

    _name, _ns, _lang, components = Whatsapp::TemplateProcessorService.new(channel: channel, template_params: params, message: message).call

    expect(components.last).to include(type: 'button', sub_type: 'flow', index: '1')
  end
end

require 'rails_helper'

RSpec.describe WhatsappFlow do
  let(:flow) { create(:whatsapp_flow) }

  it 'builds a flow_token that points back to the Meta Flow' do
    token = described_class.build_token('123456')

    expect(token).to start_with('cwflow.123456.')
    expect(described_class.meta_flow_id_from_token(token)).to eq('123456')
    expect(described_class.meta_flow_id_from_token('unused')).to be_nil
    expect(described_class.meta_flow_id_from_token(nil)).to be_nil
  end

  it 'only sends published or throttled Flows' do
    expect(build(:whatsapp_flow, status: 'PUBLISHED')).to be_sendable
    expect(build(:whatsapp_flow, status: 'THROTTLED')).to be_sendable
    expect(build(:whatsapp_flow, status: 'DRAFT')).not_to be_sendable
    expect(build(:whatsapp_flow, status: 'DEPRECATED')).not_to be_sendable
  end

  it 'reads labels and option titles' do
    expect(flow.label_for('full_name')).to eq('Nome completo')
    expect(flow.label_for('missing')).to be_nil
    expect(flow.option_title('plan', '1_pro')).to eq('Profissional')
    expect(flow.screen_ids).to eq(%w[WELCOME DETAILS])
  end

  it 'maps answers to name, email, phone or a contact attribute of the account' do
    create(:custom_attribute_definition, account: flow.account, attribute_model: :contact_attribute, attribute_key: 'cpf')
    create(:custom_attribute_definition, account: flow.account, attribute_model: :conversation_attribute, attribute_key: 'pedido')

    expect(flow.update(contact_mapping: { 'full_name' => 'name', 'email' => 'email', 'doc' => 'custom_attribute:cpf' })).to be(true)
    expect(flow.update(contact_mapping: { 'whatsapp' => 'phone' })).to be(true)
    expect(flow.update(contact_mapping: { 'doc' => 'custom_attribute:pedido' })).to be(false)
    expect(flow.update(contact_mapping: { 'doc' => 'phone_number' })).to be(false)
  end
end

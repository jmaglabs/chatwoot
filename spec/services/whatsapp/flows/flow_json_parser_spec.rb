require 'rails_helper'

RSpec.describe Whatsapp::Flows::FlowJsonParser do
  let(:json) do
    {
      'version' => '7.3',
      'screens' => [
        { 'id' => 'WELCOME', 'title' => 'Boas-vindas', 'layout' => { 'type' => 'SingleColumnLayout', 'children' => [
          { 'type' => 'TextInput', 'name' => 'full_name', 'label' => 'Nome completo' },
          { 'type' => 'TextInput', 'name' => 'dynamic', 'label' => '${data.label}' },
          { 'type' => 'Form', 'name' => 'form', 'children' => [
            { 'type' => 'RadioButtonsGroup', 'name' => 'plan', 'label' => 'Plano',
              'data-source' => [{ 'id' => '0_basic', 'title' => 'Básico' }, { 'id' => '1_pro', 'title' => 'Profissional' }] }
          ] }
        ] } },
        { 'id' => 'DONE', 'title' => '${data.title}', 'terminal' => true, 'layout' => { 'children' => [
          { 'type' => 'OptIn', 'name' => 'accepts', 'label' => 'Aceito os termos' }
        ] } }
      ]
    }
  end

  it 'reads screens, labels and option titles, skipping dynamic texts' do
    result = described_class.new(json).perform

    expect(result[:screens]).to eq([{ 'id' => 'WELCOME', 'title' => 'Boas-vindas' }, { 'id' => 'DONE' }])
    expect(result[:field_labels]).to eq('full_name' => 'Nome completo', 'plan' => 'Plano', 'accepts' => 'Aceito os termos')
    expect(result[:field_options]).to eq('plan' => { '0_basic' => 'Básico', '1_pro' => 'Profissional' })
  end

  it 'accepts anything without breaking' do
    expect(described_class.new(nil).perform).to eq(screens: [], field_labels: {}, field_options: {})
    expect(described_class.new({ 'screens' => 'x' }).perform[:screens]).to eq([])
  end
end

require 'rails_helper'

RSpec.describe Integrations::ExternalContactLookup::ResponseParser do
  def parse(payload)
    described_class.parse(payload.is_a?(String) ? payload : payload.to_json)
  end

  def contract_error(payload)
    parse(payload)
  rescue described_class::ContractError => e
    e.code
  end

  it 'parses a found contact with fields' do
    result = parse(
      found: true,
      name: 'Maria Exemplo',
      external_id: 'CLI-0001',
      profile_url: 'https://crm.example.com/clientes/CLI-0001',
      fields: [
        { label: 'Plano', value: 'Ouro', type: 'badge', color: 'green' },
        { label: 'Cliente desde', value: '2021-03-04', type: 'date' },
        { label: 'Pedidos', value: 12, type: 'number' },
        { label: 'Contrato', value: 'https://crm.example.com/contratos/9', type: 'link' },
        { label: 'Cidade', value: 'Curitiba' }
      ]
    )

    expect(result.payload).to eq(
      found: true,
      name: 'Maria Exemplo',
      external_id: 'CLI-0001',
      profile_url: 'https://crm.example.com/clientes/CLI-0001',
      fields: [
        { label: 'Plano', value: 'Ouro', type: 'badge', color: 'green' },
        { label: 'Cliente desde', value: '2021-03-04', type: 'date' },
        { label: 'Pedidos', value: '12', type: 'number' },
        { label: 'Contrato', value: 'https://crm.example.com/contratos/9', type: 'link' },
        { label: 'Cidade', value: 'Curitiba', type: 'text' }
      ]
    )
    expect(result.warnings).to be_empty
  end

  it 'parses a not found answer and ignores the rest' do
    result = parse(found: false, name: 'Ignorado', fields: [{ label: 'x', value: 'y' }])

    expect(result.payload).to eq(found: false)
  end

  it 'explains answers that are not a JSON object' do
    expect(contract_error('{"found": tru')).to eq(:invalid_json)
    expect(contract_error('<html>erro</html>')).to eq(:invalid_json)
    expect(contract_error('[1, 2]')).to eq(:not_an_object)
  end

  it 'explains missing or wrong contract fields' do
    expect(contract_error({ name: 'Maria' })).to eq(:missing_found)
    expect(contract_error({ found: 'yes' })).to eq(:found_not_boolean)
    expect(contract_error({ found: true })).to eq(:missing_name)
    expect(contract_error({ found: true, name: '   ' })).to eq(:missing_name)
    expect(contract_error({ found: true, name: 'Maria', fields: 'Plano: Ouro' })).to eq(:fields_not_a_list)
  end

  it 'keeps at most 20 fields and warns' do
    fields = Array.new(25) { |i| { label: "Campo #{i + 1}", value: "Valor #{i + 1}" } }
    result = parse(found: true, name: 'Maria', fields: fields)

    expect(result.payload[:fields].size).to eq(20)
    expect(result.warnings).to include({ code: :too_many_fields, count: 25, max: 20 })
  end

  it 'turns unknown types into text and unknown colors into gray' do
    result = parse(found: true, name: 'Maria', fields: [
                     { label: 'A', value: '1', type: 'html' },
                     { label: 'B', value: 'Ativo', type: 'badge', color: 'purple' },
                     { label: 'C', value: 'Inativo', type: 'BADGE', color: 'RED' }
                   ])

    expect(result.payload[:fields]).to eq([
                                            { label: 'A', value: '1', type: 'text' },
                                            { label: 'B', value: 'Ativo', type: 'badge', color: 'gray' },
                                            { label: 'C', value: 'Inativo', type: 'badge', color: 'red' }
                                          ])
    expect(result.warnings.pluck(:code)).to eq(%i[unknown_type unknown_color])
  end

  it 'only keeps https links' do
    result = parse(found: true, name: 'Maria', profile_url: 'javascript:alert(1)', fields: [
                     { label: 'Site', value: 'http://crm.example.com', type: 'link' },
                     { label: 'Script', value: 'javascript:alert(1)', type: 'link' },
                     { label: 'Com senha', value: 'https://user:pass@crm.example.com', type: 'link' }
                   ])

    expect(result.payload[:profile_url]).to be_nil
    expect(result.payload[:fields].pluck(:type)).to eq(%w[text text text])
    expect(result.warnings.pluck(:code)).to eq(%i[profile_url_ignored link_ignored link_ignored link_ignored])
  end

  it 'treats HTML as plain text and strips control characters' do
    result = parse(found: true, name: "<b>Maria</b>\u0000\u0007", fields: [{ label: 'Obs', value: '<img src=x onerror=alert(1)>' }])

    expect(result.payload[:name]).to eq('<b>Maria</b>')
    expect(result.payload[:fields].first[:value]).to eq('<img src=x onerror=alert(1)>')
  end

  it 'cuts long texts' do
    result = parse(found: true, name: 'M' * 300, external_id: 'X' * 150,
                   fields: [{ label: 'L' * 100, value: 'V' * 900 }])

    expect(result.payload[:name].length).to eq(200)
    expect(result.payload[:external_id].length).to eq(100)
    expect(result.payload[:fields].first[:label].length).to eq(60)
    expect(result.payload[:fields].first[:value].length).to eq(500)
  end

  it 'ignores incomplete fields and objects as values' do
    result = parse(found: true, name: 'Maria', fields: [
                     'texto solto',
                     { label: 'Sem valor' },
                     { label: 'Objeto', value: { nested: true } },
                     { label: 'Ativo', value: true }
                   ])

    expect(result.payload[:fields]).to eq([{ label: 'Ativo', value: 'true', type: 'text' }])
    expect(result.warnings).to eq([
                                    { code: :field_ignored, position: 1 },
                                    { code: :field_incomplete, position: 2 },
                                    { code: :field_incomplete, position: 3 }
                                  ])
  end
end

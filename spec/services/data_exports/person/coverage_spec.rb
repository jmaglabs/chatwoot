require 'rails_helper'

# Tabela nova ligada a contato, conversa ou mensagem precisa de uma regra:
# entra na exportação dos dados da pessoa (LGPD) ou fica de fora com motivo.
RSpec.describe DataExports::Person::Coverage do
  let(:connection) { ActiveRecord::Base.connection }
  let(:linked_tables) do
    connection.tables.select { |table| connection.columns(table).any? { |column| %w[contact_id conversation_id message_id].include?(column.name) } }
  end

  it 'has one rule for each table linked to a contact, a conversation or a message', :aggregate_failures do
    ruled = described_class::EXPORTED.keys + described_class::IGNORED.keys
    expect(linked_tables - ruled).to be_empty, "sem regra em DataExports::Person::Coverage: #{linked_tables - ruled}"
    expect(ruled - linked_tables).to be_empty
    expect(ruled).to eq(ruled.uniq)
  end

  it 'sends each exported table to a real section and gives a reason for each ignored one', :aggregate_failures do
    sections = DataExports::Person::Records::SECTIONS + %i[person conversations]
    expect(described_class::EXPORTED.values - sections).to be_empty
    expect(sections - described_class::EXPORTED.values - [:person]).to be_empty
    expect(described_class::IGNORED.values).to all(be_present)
  end
end

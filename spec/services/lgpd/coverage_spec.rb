require 'rails_helper'

# Tabela nova ligada a contato, conversa ou mensagem precisa dizer o que a
# anonimização (LGPD) faz com ela.
RSpec.describe Lgpd::Coverage do
  let(:connection) { ActiveRecord::Base.connection }
  let(:linked_tables) do
    connection.tables.select { |table| connection.columns(table).any? { |column| %w[contact_id conversation_id message_id].include?(column.name) } }
  end

  it 'has one rule for each table linked to a contact, a conversation or a message', :aggregate_failures do
    ruled = described_class::RULES.keys
    expect(linked_tables - ruled).to be_empty, "sem regra em Lgpd::Coverage: #{linked_tables - ruled}"
    expect(ruled - linked_tables).to be_empty
    expect(described_class::RULES.values).to all(be_present)
  end

  it 'describes only real tables in the list of tables without a link' do
    expect(described_class::UNLINKED.keys - connection.tables).to be_empty
  end
end

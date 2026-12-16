require 'rails_helper'

RSpec.describe Crm::Funnels::TaskTitle do
  it 'uses the contact name' do
    conversation = create(:conversation)
    conversation.contact.update!(name: 'Maria Souza')

    expect(described_class.for(conversation)).to eq('Maria Souza')
  end

  it 'falls back to the conversation number in the account language' do
    pt_account = create(:account, locale: 'pt_BR')
    conversation = create(:conversation, account: pt_account)
    conversation.contact.update!(name: '')
    en_conversation = create(:conversation)
    en_conversation.contact.update!(name: '')

    expect(described_class.for(conversation)).to eq("Conversa ##{conversation.display_id}")
    expect(described_class.for(en_conversation)).to eq("Conversation ##{en_conversation.display_id}")
  end

  it 'uses the mail subject for email inboxes' do
    account = create(:account)
    inbox = create(:inbox, :with_email, account: account)
    conversation = create(:conversation, account: account, inbox: inbox, additional_attributes: { 'mail_subject' => 'Pedido 42' })

    expect(described_class.for(conversation)).to eq('Pedido 42')
  end
end

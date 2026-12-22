require 'rails_helper'

RSpec.describe Crm::AiTeam::Qualifier::OptOut do
  let(:account) { create(:account) }
  let(:contacted) do
    create(:contact, account: account, phone_number: '+5521966777001', contact_type: :lead,
                     additional_attributes: { 'qualifier' => { 'score' => 80, 'first_contact_at' => 2.days.ago.utc.iso8601 } })
  end
  let(:conversation) { create(:conversation, account: account, contact: contacted) }

  def reply(text, contact: contacted, **extra)
    create(:message, account: account, conversation: conversation, sender: contact, message_type: :incoming, content: text, **extra)
  end

  it 'puts who answers that they do not want to receive in the block list' do
    ['Não quero receber', 'SAIR', 'parar.', 'Não quero mais, obrigado', 'Me tire da lista!'].each_with_index do |text, index|
      contact = create(:contact, account: account, phone_number: "+55219667771#{index.to_s.rjust(2, '0')}",
                                 additional_attributes: { 'qualifier' => { 'first_contact_at' => 2.days.ago.utc.iso8601 } })

      described_class.check(reply(text, contact: contact))

      expect(ContactBlacklist.blocked?(contact)).to be(true), text
    end
  end

  it 'only counts a lone "Cancelar" or "Sair" in the first days after the first contact' do
    contacted.update!(additional_attributes: { 'qualifier' => { 'first_contact_at' => 40.days.ago.utc.iso8601 } })

    described_class.check(reply('Cancelar'))
    expect(ContactBlacklist.blocked?(contacted)).to be(false)

    described_class.check(reply('Não quero mais receber'))
    expect(ContactBlacklist.blocked?(contacted)).to be(true)
  end

  it 'blocks from the listener of customer messages' do
    message = reply('Não quero receber')

    CrmSendStopListener.instance.message_created(Events::Base.new('message.created', Time.zone.now, message: message))

    expect(ContactBlacklist.blocked?(contacted)).to be(true)
  end

  it 'leaves alone ordinary answers, private notes and contacts the Qualificador never wrote to' do
    described_class.check(reply('Quero saber o preço, não pare de responder'))
    described_class.check(reply('Pode parar de mandar o boleto antigo e mandar o novo?'))
    described_class.check(reply('sair', private: true))
    stranger = create(:contact, account: account, phone_number: '+5521966777009')
    described_class.check(reply('sair', contact: stranger))

    expect(ContactBlacklist.blocked?(contacted)).to be(false)
    expect(ContactBlacklist.blocked?(stranger)).to be(false)
  end
end

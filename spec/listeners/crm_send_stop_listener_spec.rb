require 'rails_helper'

describe CrmSendStopListener do
  let(:listener) { described_class.instance }
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:contact) { conversation.contact }

  def receive(content, **attributes)
    message = create(:message, { account: account, conversation: conversation, inbox: conversation.inbox, sender: contact,
                                 message_type: :incoming, content: content }.merge(attributes))
    listener.message_created(Events::Base.new('message.created', Time.zone.now, message: message))
    message
  end

  it 'marks the contact when the customer sends an exit keyword' do
    message = receive('Parar!')

    opt_out = CrmContactOptOut.find_by(contact_id: contact.id)
    expect(opt_out).to have_attributes(account_id: account.id, reason: 'keyword', keyword: 'PARAR', source_message_id: message.id,
                                       created_by_id: nil)
  end

  it 'never replies to the customer' do
    expect { receive('SAIR') }.to change(CrmContactOptOut, :count).by(1)
    expect(conversation.messages.where.not(message_type: :incoming)).to be_empty
    expect(CrmOutboundMessage.count).to eq(0)
  end

  it 'ignores a keyword inside a longer sentence' do
    expect { receive('Não quero sair do grupo') }.not_to change(CrmContactOptOut, :count)
  end

  it 'uses the keywords configured for the account' do
    create(:crm_send_setting, account: account, opt_out_keywords: ['DESCADASTRAR'])

    expect { receive('sair') }.not_to change(CrmContactOptOut, :count)
    expect { receive('descadastrar') }.to change(CrmContactOptOut, :count).by(1)
  end

  it 'does nothing when keyword detection is off' do
    create(:crm_send_setting, account: account, opt_out_enabled: false)

    expect { receive('SAIR') }.not_to change(CrmContactOptOut, :count)
  end

  it 'ignores agent messages and private notes' do
    agent = create(:user, account: account, role: :agent)

    expect { receive('SAIR', message_type: :outgoing, sender: agent) }.not_to change(CrmContactOptOut, :count)
    expect { receive('SAIR', message_type: :outgoing, sender: agent, private: true) }.not_to change(CrmContactOptOut, :count)
  end

  it 'keeps the first opt-out when the keyword comes again' do
    receive('stop')
    first = CrmContactOptOut.last

    expect { receive('STOP') }.not_to change(CrmContactOptOut, :count)
    expect(first.reload.source_message_id).to eq(Message.where(content: 'stop').last.id)
  end

  it 'is wired to the async dispatcher' do
    expect(AsyncDispatcher.new.listeners).to include(described_class.instance)
  end
end

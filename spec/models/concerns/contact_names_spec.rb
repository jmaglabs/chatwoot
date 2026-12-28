require 'rails_helper'

RSpec.describe ContactNames do
  let(:account) { create(:account) }
  let(:contact) { create(:contact, account: account, name: 'José Nasser') }

  it 'stores blank extra names as nil and trims the others' do
    contact.update!(internal_name: '  José   VIP centro ', whatsapp_name: '   ')

    expect(contact.reload).to have_attributes(internal_name: 'José VIP centro', whatsapp_name: nil)
  end

  it 'keeps the WhatsApp name apart without touching the contact name' do
    contact.remember_whatsapp_name!(' .volney Junqueira ')

    expect(contact.reload).to have_attributes(name: 'José Nasser', whatsapp_name: '.volney Junqueira')
  end

  it 'does not save again when the WhatsApp name did not change' do
    contact.remember_whatsapp_name!('Volney')

    expect { contact.remember_whatsapp_name!('Volney') }.not_to(change { contact.reload.updated_at })
  end

  it 'ignores a blank WhatsApp name' do
    contact.update!(whatsapp_name: 'Volney')
    contact.remember_whatsapp_name!('  ')

    expect(contact.reload.whatsapp_name).to eq('Volney')
  end

  describe '#real_name' do
    let(:page) { create(:channel_facebook_page, account: account) }

    def named_by_id(channel)
      create(:contact, account: account, name: '3383290475046708').tap do |person|
        create(:contact_inbox, contact: person, inbox: channel.inbox, source_id: '3383290475046708')
      end
    end

    before { stub_request(:post, /graph.facebook.com/) }

    it 'is the name of the contact' do
      expect(contact.real_name).to eq('José Nasser')
      expect(create(:contact, account: account, name: '5521999990000').real_name).to eq('5521999990000')
    end

    it 'is empty for who is only known by their id in a Facebook page' do
      person = named_by_id(page)

      expect(person.real_name).to be_nil
      person.update!(name: 'Jane Dae')
      expect(person.real_name).to eq('Jane Dae')
    end

    it 'leaves the id out of variables, chatbot rules and AI' do
      person = named_by_id(page)
      conversation = create(:conversation, account: account, inbox: page.inbox, contact: person, contact_inbox: person.contact_inboxes.first)
      message = create(:message, account: account, conversation: conversation, message_type: :outgoing,
                                 content: 'Oi {{contact.first_name}}{{contact.name}}{{contact.last_name}}!')

      expect(message.content).to eq('Oi !')
      expect(Crm::Followups::Template.render('Oi {{contact.first_name}}, tudo bem?', conversation)).to eq('Oi, tudo bem?')
      expect(Crm::Chatbots::Template.render('Oi {{contact.name}}!', conversation)).to eq('Oi!')
      expect(Crm::Chatbots::Rules.new(conversation).met?('type' => 'field', 'operator' => 'empty', 'field' => 'contact.name')).to be(true)
      expect(person.to_llm_text).not_to include('3383290475046708')
    end
  end

  it 'keeps the internal name out of the data sent to widgets and webhooks' do
    contact.update!(internal_name: 'Cliente VIP')

    expect(contact.push_event_data).not_to have_key(:internal_name)
    expect(contact.webhook_data).not_to have_key(:internal_name)
    expect(contact.agent_names_data).to eq(internal_name: 'Cliente VIP', whatsapp_name: nil)
  end
end

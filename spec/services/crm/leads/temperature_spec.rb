require 'rails_helper'

RSpec.describe Crm::Leads::Temperature do
  let(:account) { create(:account) }
  let(:user) { create(:user, account: account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:contact) { conversation.contact }
  let!(:mark) { create(:crm_lead_mark, account: account, contact: contact) }
  let(:changes) { CrmLeadChange.where(contact_id: contact.id, field: 'temperature').order(:id) }

  def incoming_message
    create(:message, account: account, conversation: conversation, inbox: conversation.inbox, sender: contact,
                     message_type: :incoming, content: 'Oi')
  end

  describe '.settings' do
    it 'is on, 3 and 7 days by default and ignores values out of range' do
      expect(described_class.settings(account)).to eq(enabled: true, hot_days: 3, warm_days: 7)

      account.update!(lead_temperature_auto: false, lead_temperature_hot_days: 5, lead_temperature_warm_days: 20)
      expect(described_class.settings(account)).to eq(enabled: false, hot_days: 5, warm_days: 20)

      account.settings.merge!('lead_temperature_hot_days' => 0, 'lead_temperature_warm_days' => 999)
      expect(described_class.settings(account)).to include(hot_days: 3, warm_days: 7)
    end
  end

  describe '.message_received' do
    it 'makes an open lead hot, keeps the moment and writes why' do
      message = incoming_message
      described_class.message_received(contact, message)

      expect(mark.reload).to have_attributes(temperature: 'hot', temperature_auto: true,
                                             last_contact_message_at: be_within(1.second).of(message.created_at))
      expect(changes.pluck(:from_value, :to_value, :reason, :user_id)).to eq([[nil, 'hot', 'auto_message', nil]])
    end

    it 'leaves customers and lost leads alone, but still keeps the moment' do
      mark.change_status!('customer', user: user)
      described_class.message_received(contact, incoming_message)

      expect(mark.reload).to have_attributes(temperature: nil, last_contact_message_at: be_present)
    end

    it 'does nothing when the account turned it off or the contact is not a lead' do
      account.update!(lead_temperature_auto: false)
      described_class.message_received(contact, incoming_message)
      expect(mark.reload.temperature).to be_nil

      other = create(:contact, account: account)
      expect { described_class.message_received(other, incoming_message) }.not_to change(CrmLeadChange, :count)
    end

    it 'writes no history when the lead is already hot' do
      mark.change_temperature!('hot', user: user)
      expect { described_class.message_received(contact, incoming_message) }.not_to change(CrmLeadChange, :count)
    end
  end

  describe '.lead_received' do
    it 'makes a lead that came from a form hot' do
      mark
      described_class.lead_received(contact)
      expect(changes.last).to have_attributes(to_value: 'hot', reason: 'auto_lead_source')
    end
  end

  describe '.cool_account' do
    it 'cools a hot lead after the hot days and a warm one after the warm days, one step per run' do
      travel_to(10.days.ago) { mark.change_temperature!('hot', user: user) }

      expect(described_class.cool_account(account)).to eq(1)
      expect(mark.reload).to have_attributes(temperature: 'warm', temperature_auto: true)

      travel_to(6.days.from_now) { described_class.cool_account(account) }
      expect(mark.reload.temperature).to eq('warm')

      travel_to(8.days.from_now) { described_class.cool_account(account) }
      expect(mark.reload.temperature).to eq('cold')
      expect(changes.pluck(:to_value, :reason)).to eq([['hot', nil], %w[warm auto_cooling], %w[cold auto_cooling]])
    end

    it 'counts from the last message of the contact' do
      travel_to(10.days.ago) { mark.change_temperature!('hot', user: user) }
      described_class.message_received(contact, travel_to(1.day.ago) { incoming_message })

      expect(described_class.cool_account(account)).to eq(0)
      expect(mark.reload.temperature).to eq('hot')
    end

    it 'follows the days of the account and leaves closed leads, cold leads and other accounts alone' do
      account.update!(lead_temperature_hot_days: 1)
      travel_to(2.days.ago) { mark.change_temperature!('hot', user: user) }
      cold = create(:crm_lead_mark, account: account)
      travel_to(30.days.ago) { cold.change_temperature!('cold', user: user) }
      lost = create(:crm_lead_mark, account: account)
      travel_to(30.days.ago) { lost.change_temperature!('hot', user: user) }
      lost.change_status!('lost', user: user, lost_reason: 'price')
      elsewhere = create(:crm_lead_mark)
      travel_to(30.days.ago) { elsewhere.change_temperature!('hot') }

      expect(described_class.cool_account(account)).to eq(1)
      expect([mark, cold, lost, elsewhere].map { |record| record.reload.temperature }).to eq(%w[warm cold hot hot])
    end

    it 'does nothing when the account turned it off' do
      account.update!(lead_temperature_auto: false)
      travel_to(30.days.ago) { mark.change_temperature!('hot', user: user) }

      expect(described_class.cool_account(account)).to eq(0)
    end
  end
end

require 'rails_helper'

RSpec.describe ActivitySituation do
  let(:account) { create(:account) }

  def contact(**attributes)
    create(:contact, account: account, **attributes)
  end

  it 'tells the situation of a contact' do
    expect(contact(last_activity_at: 29.days.ago).situation).to eq('active')
    expect(contact(last_activity_at: 31.days.ago).situation).to eq('inactive')
    expect(contact(last_activity_at: nil).situation).to eq('inactive')
    expect(contact(last_activity_at: nil).situation(online: true)).to eq('online')
    expect(contact(last_activity_at: 1.day.ago, blocked: true).situation(online: true)).to eq('blocked')
  end

  it 'tells the situation of a company from its last activity' do
    expect(create(:company, account: account, last_activity_at: 1.day.ago).situation).to eq('active')
    expect(create(:company, account: account, last_activity_at: nil).situation).to eq('inactive')
  end

  describe '.in_situation' do
    let!(:recent) { contact(last_activity_at: 1.day.ago) }
    let!(:old) { contact(last_activity_at: 30.days.ago - 1.minute) }
    let!(:never) { contact(last_activity_at: nil) }
    let!(:old_online) { contact(last_activity_at: 60.days.ago) }
    let!(:blocked) { contact(last_activity_at: 1.day.ago, blocked: true) }
    let(:online_ids) { [old_online.id.to_s, blocked.id.to_s] }

    def ids(situation)
      account.contacts.in_situation(situation, online_ids: online_ids).ids
    end

    it 'puts each contact in the filter of its situation, and the filters add up to the whole list' do
      expect(ids('active')).to contain_exactly(recent.id, old_online.id)
      expect(ids('inactive')).to contain_exactly(old.id, never.id)
      expect(ids('online')).to contain_exactly(old_online.id)
      expect(ids('blocked')).to contain_exactly(blocked.id)
      expect(%w[active inactive blocked].sum { |situation| ids(situation).size }).to eq(account.contacts.count)
    end

    it 'has no one online when the presence list is empty' do
      expect(account.contacts.in_situation('online')).to be_empty
      expect(account.contacts.in_situation('inactive')).to contain_exactly(old, never, old_online)
    end

    it 'has no blocked companies' do
      create(:company, account: account)
      expect(account.companies.in_situation('blocked')).to be_empty
    end

    it 'refuses an unknown situation' do
      expect { account.contacts.in_situation('maybe') }.to raise_error(described_class::UnknownSituation)
    end
  end
end

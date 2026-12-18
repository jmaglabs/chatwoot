require 'rails_helper'

RSpec.describe ContactListFinder do
  let(:account) { create(:account) }
  let(:user) { create(:user, account: account) }

  def contact(name, **attributes)
    create(:contact, :with_email, account: account, name: name, **attributes)
  end

  def names(params)
    described_class.new(account, user, params.with_indifferent_access).perform.map(&:name)
  end

  before do
    contact('Ana Recente', last_activity_at: 1.day.ago).add_labels(['vip'])
    contact('Ana Antiga', last_activity_at: 90.days.ago).add_labels(['vip'])
    contact('Bia Recente', last_activity_at: 1.day.ago)
    contact('Ana Bloqueada', last_activity_at: 1.day.ago, blocked: true).add_labels(['vip'])
    create(:contact, :with_email, name: 'Ana de outra conta', last_activity_at: 1.day.ago)
  end

  it 'joins search, label and situation' do
    expect(names(q: 'ana', situation: 'active')).to contain_exactly('Ana Recente')
    expect(names(labels: ['vip'], situation: 'inactive')).to contain_exactly('Ana Antiga')
    expect(names(q: 'recente')).to contain_exactly('Ana Recente', 'Bia Recente')
    expect(names(situation: 'blocked')).to contain_exactly('Ana Bloqueada')
  end

  it 'finds a Brazilian phone with and without the ninth digit' do
    contact('Com nono', phone_number: '+5511990000001')
    contact('Sem nono', phone_number: '+551130000002')

    expect(names(q: '+551190000001')).to contain_exactly('Com nono')
    expect(names(q: '30000002')).to contain_exactly('Sem nono')
  end

  it 'joins the advanced filters with search and situation' do
    payload = [{ attribute_key: 'name', filter_operator: 'contains', values: ['Ana'], query_operator: nil }]

    expect(names(payload: payload)).to contain_exactly('Ana Recente', 'Ana Antiga', 'Ana Bloqueada')
    expect(names(payload: payload, situation: 'active')).to contain_exactly('Ana Recente')
    expect(names(payload: payload, q: 'antiga')).to contain_exactly('Ana Antiga')
  end

  it 'shows who is online, even a visitor without contact details' do
    visitor = create(:contact, account: account, name: 'Visitante')
    allow(OnlineStatusTracker).to receive(:get_available_contact_ids).with(account.id).and_return([visitor.id.to_s])

    expect(names(situation: 'online')).to contain_exactly('Visitante')
    expect(names({})).not_to include('Visitante')
  end

  it 'keeps the leads tab with its own contacts' do
    lead = contact('Ana Lead', last_activity_at: 1.day.ago)
    create(:crm_lead, account: account, contact: lead) if FactoryBot.factories.registered?(:crm_lead)
    relation = described_class.new(account, user, { leads: 'true', situation: 'active' }.with_indifferent_access).perform

    expect(relation.to_a).to match_array(account.contacts.marked_as_lead.in_situation('active'))
  end
end

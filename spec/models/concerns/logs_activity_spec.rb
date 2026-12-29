require 'rails_helper'

RSpec.describe LogsActivity do
  let(:account) { create(:account) }
  let(:user) { create(:user, account: account) }

  def as_user(&)
    AuditLogs::Recorder.with_actor(user, '198.51.100.7', &)
  end

  def logged(type)
    Audited::Audit.where(auditable_type: type).reorder(:id).map { |audit| [audit.action, audit.audited_changes] }
  end

  it 'tells who created, changed and deleted, with the name and the columns only' do
    as_user do
      label = create(:label, account: account, title: 'vip', color: '#111111')
      label.update!(color: '#222222')
      label.destroy!
    end

    expect(logged('Label')).to eq([['create', { 'record_name' => 'vip' }],
                                   ['update', { 'record_name' => 'vip', 'fields' => ['color'] }],
                                   ['destroy', { 'record_name' => 'vip' }]])
    expect(Audited::Audit.where(auditable_type: 'Label').map(&:user).uniq).to eq([user])
  end

  it 'tells nothing when it was not a person' do
    create(:label, account: account).destroy!

    expect(logged('Label')).to be_empty
  end

  it 'keeps no data of a contact' do
    as_user do
      contact = create(:contact, account: account, name: 'Maria', email: 'maria@example.com')
      contact.update!(name: 'Maria Silva', last_activity_at: Time.current)
      contact.update!(last_activity_at: 1.minute.from_now)
      contact.destroy!
    end

    expect(logged('Contact')).to eq([['create', {}], ['update', { 'fields' => ['name'] }], ['destroy', {}]])
  end

  it 'says that a contact was merged, not deleted' do
    base, other = create_list(:contact, 2, account: account)

    as_user { ContactMergeAction.new(account: account, base_contact: base, mergee_contact: other).perform }

    expect(Audited::Audit.where(auditable_type: 'Contact', auditable_id: other.id).pluck(:action)).to eq(['merge'])
  end

  it 'does not tell the parts that go with what was deleted' do
    funnel = create(:crm_funnel, account: account)
    create(:crm_funnel_stage, funnel: funnel, account: account)

    as_user { funnel.reload.destroy! }

    expect(logged('CrmFunnel').map(&:first)).to eq(['destroy'])
    expect(logged('CrmFunnelStage')).to be_empty
  end

  it 'tells once what is saved while it is typed' do
    article = create(:article, account: account, portal: create(:portal, account: account), author: user)

    as_user do
      article.update!(title: 'Um')
      article.update!(title: 'Um dois')
      travel_to(2.hours.from_now) { article.update!(title: 'Um dois três') }
    end

    expect(logged('Article').map(&:first)).to eq(%w[update update])
  end
end

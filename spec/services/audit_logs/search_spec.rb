require 'rails_helper'

RSpec.describe AuditLogs::Search do
  let(:account) { create(:account) }
  let(:user) { create(:user, account: account) }

  def found(**filters)
    described_class.new(account, **filters).audits.map { |audit| [audit.auditable_type, audit.action] }
  end

  before do
    user
    Audited::Audit.delete_all
  end

  it 'leaves out what was done in Super Admin' do
    account.update!(name: 'Outro nome')
    create(:account_user, account: account, user: create(:user))
    Audited::Audit.create!(auditable: account, associated: account, user: user, action: 'update',
                           audited_changes: { 'modules' => [[], ['ai_agents']], 'super_admin' => 'Dono' })
    AuditLogs::Recorder.with_actor(user, nil) { create(:team, account: account) }

    expect(found).to eq([%w[Team create]])
  end

  it 'keeps what a person of the account did to the account and its people' do
    AuditLogs::Recorder.with_actor(user, nil) do
      account.update!(name: 'Outro nome')
      create(:account_user, account: account, user: create(:user))
    end

    expect(found).to contain_exactly(%w[Account update], %w[AccountUser create])
  end

  it 'finds only the deletions, and the types of one subject together' do
    AuditLogs::Recorder.with_actor(user, nil) do
      funnel = create(:crm_funnel, account: account)
      create(:label, account: account).destroy!
      funnel.update!(name: 'Vendas novas')
    end

    expect(found(deletions: true)).to eq([%w[Label destroy]])
    expect(found(types: ['CrmFunnel'])).to include(%w[CrmFunnel update])
    expect(found(types: ['CrmFunnel']).map(&:first).uniq - %w[CrmFunnel CrmFunnelStage]).to be_empty
  end

  it 'counts a deleted WhatsApp template as a deletion' do
    inbox = create(:inbox, account: account)
    %w[create destroy].each { |action| AuditLogs::Recorder.whatsapp_template(inbox, user, nil, action: action, template: { 'name' => 'promo' }) }

    expect(found(deletions: true)).to eq([%w[Inbox template_destroy]])
  end
end

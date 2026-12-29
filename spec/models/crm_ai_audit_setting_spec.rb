require 'rails_helper'

RSpec.describe CrmAiAuditSetting do
  let(:account) { create(:account, locale: 'pt_BR') }

  it 'starts off and saves the example criteria once' do
    setting = described_class.for!(account)

    expect(setting).to have_attributes(enabled: false, audience: 'both', run_at: '23:00', share_with_agents: false)
    expect(CrmAiAuditCriterion.where(account_id: account.id).ordered.pluck(:name)).to eq(
      ['Cordialidade', 'Tempo de resposta', 'Resolveu o problema', 'Seguiu o roteiro', 'Ofereceu o próximo passo']
    )
    expect(described_class.for!(account)).to eq(setting)
    expect(CrmAiAuditCriterion.where(account_id: account.id).count).to eq(5)
  end

  it 'validates the time, the limit and the inboxes of the account' do
    setting = described_class.for(account)
    setting.assign_attributes(run_at: '24:00', audience: 'everyone', inbox_ids: [create(:inbox).id])

    expect(setting).not_to be_valid
    expect(setting.errors.attribute_names).to contain_exactly(:run_at, :audience, :inbox_ids)
  end

  it 'rates resolved and snoozed conversations until an administrator chooses others, at least one' do
    setting = described_class.for!(account)
    expect(setting.conversation_statuses).to eq(%w[resolved snoozed])

    expect(setting.update(conversation_statuses: ['open', 'open', ''])).to be(true)
    expect(setting.conversation_statuses).to eq(['open'])
    expect(setting.update(conversation_statuses: [])).to be(false)
    expect(setting.update(conversation_statuses: %w[open closed])).to be(false)
  end

  it 'is due once a day after its time, rating the day before when it runs before noon' do
    zone = ActiveSupport::TimeZone['America/Sao_Paulo']
    night = described_class.new(account: account, run_at: '23:00')
    early = described_class.new(account: account, run_at: '00:30')

    expect(night.due_at?(zone.local(2026, 12, 20, 22, 59))).to be(false)
    expect(night.due_at?(zone.local(2026, 12, 20, 23, 0))).to be(true)
    expect(night.report_date_at(zone.local(2026, 12, 20, 23, 0))).to eq(Date.new(2026, 12, 20))
    expect(early.report_date_at(zone.local(2026, 12, 21, 0, 45))).to eq(Date.new(2026, 12, 20))

    night.last_run_on = Date.new(2026, 12, 20)
    expect(night.due_at?(zone.local(2026, 12, 20, 23, 30))).to be(false)
  end
end

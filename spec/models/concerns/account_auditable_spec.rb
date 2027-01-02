require 'rails_helper'

RSpec.describe AccountAuditable do
  let(:account) { create(:account) }

  def account_audits
    Audited::Audit.where(associated_type: 'Account', associated_id: account.id)
  end

  it 'records configuration changes against the account' do
    inbox = create(:inbox, account: account)
    inbox.update!(name: 'Atendimento')
    team = create(:team, account: account)
    create(:automation_rule, account: account)
    create(:macro, account: account)
    account.update!(name: 'Nova razão social')

    expect(account_audits.pluck(:auditable_type, :action)).to include(
      %w[Inbox create], %w[Inbox update], %w[Team create], %w[AutomationRule create], %w[Macro create], %w[Account update]
    )
    expect(account_audits.find_by(auditable: team).associated).to eq(account)
  end

  it 'records team and inbox membership with the account' do
    user = create(:user, account: account)
    team = create(:team, account: account)
    inbox = create(:inbox, account: account)

    create(:team_member, team: team, user: user)
    create(:inbox_member, inbox: inbox, user: user)

    expect(account_audits.where(auditable_type: %w[TeamMember InboxMember]).pluck(:auditable_type, :audited_changes)).to contain_exactly(
      ['TeamMember', { 'team_id' => team.id, 'user_id' => user.id }],
      ['InboxMember', { 'inbox_id' => inbox.id, 'user_id' => user.id }]
    )
  end

  it 'keeps only the role, the custom role, the availability, the systems and the user on account users' do
    user = create(:user, account: account, role: :agent)
    account_user = user.account_users.first
    account_user.update!(active_at: Time.current)
    account_user.update!(availability: :busy)

    audits = account_audits.where(auditable: account_user)
    expect(audits.first.audited_changes.keys).to contain_exactly('role', 'custom_role_id', 'availability', 'user_id', 'systems')
    expect(audits.where(action: 'update').map(&:audited_changes)).to eq([{ 'availability' => [0, 2] }])
  end

  it 'redacts automation and macro contents' do
    rule = create(:automation_rule, account: account)
    rule.update!(actions: [{ 'action_name' => 'send_webhook_event', 'action_params' => ['https://example.com/?token=abc'] }])

    expect(account_audits.where(auditable: rule).last.audited_changes['actions']).to eq(%w[[REDACTED] [REDACTED]])
  end

  it 'leaves account settings and limits out' do
    expect { account.update!(limits: { agents: 5 }, settings: { auto_resolve_after: 60 }) }
      .not_to(change { account_audits.where(auditable: account).count })
  end
end

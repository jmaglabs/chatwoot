require 'rails_helper'

RSpec.describe AuditLogs::Names do
  let(:account) { create(:account) }
  let(:user) { create(:user, account: account, name: 'Ana', display_name: 'Ana') }
  let(:names) { described_class.new(account.id) }

  def audit(record, action: 'update', **changes)
    Audited::Audit.create!(auditable_type: record.class.name, auditable_id: record.id, associated: account, action: action,
                           audited_changes: changes.stringify_keys)
  end

  it 'names the record and what its changes mention' do
    inbox = create(:inbox, account: account, name: 'WhatsApp')
    member = create(:inbox_member, inbox: inbox, user: user)

    expect(names.of(audit(member, inbox_id: inbox.id, user_id: user.id))).to eq(inbox_id: 'WhatsApp', user_id: 'Ana')
    expect(names.of(audit(inbox, greeting_enabled: [false, true]))).to eq(record: 'WhatsApp')
  end

  it 'names what was deleted by what its own audit kept' do
    team = create(:team, account: account, name: 'suporte')
    AuditLogs::Recorder.with_actor(user, nil) { team.destroy! }

    expect(names.of(audit(user, team_id: team.id))).to eq(team_id: 'suporte')
  end

  it 'names a contact only while it exists' do
    contact = create(:contact, account: account, name: 'Maria')
    change = audit(contact, fields: ['name'])
    expect(names.of(change)).to eq(record: 'Maria')

    AuditLogs::Recorder.with_actor(user, nil) { contact.destroy! }
    gone = Audited::Audit.find_by!(auditable_type: 'Contact', auditable_id: contact.id, action: 'destroy')

    expect(described_class.new(account.id).of(gone)).to eq({})
  end

  it 'never names something of another account' do
    other = create(:inbox, account: create(:account), name: 'De fora')

    expect(names.of(audit(user, inbox_id: other.id))).to eq({})
  end
end

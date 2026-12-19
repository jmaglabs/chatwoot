require 'rails_helper'

describe Whatsapp::ServiceWindow::SettingsChange do
  subject(:change) { described_class.new(super_admin, '10.0.0.1') }

  let(:super_admin) { create(:super_admin) }
  let(:settings) { Whatsapp::ServiceWindow::Settings }

  before { GlobalConfig.clear_cache }
  after { GlobalConfig.clear_cache }

  it 'saves, takes effect at once and keeps who, when, where, from what to what and why' do
    expect(settings.current.standard_duration).to eq(24.hours)

    expect(change.save({ standard_hours: '12', events: { inbound_call_unanswered: 'none' } }, reason: ' Teste ')).to be(true)

    expect(change).to be_changed
    expect(settings.current.standard_duration).to eq(12.hours)
    expect(settings.current.effective_choice('inbound_call_unanswered')).to eq('none')
    expect(described_class.history.first).to have_attributes(user: super_admin, comment: 'Teste', remote_address: '10.0.0.1', associated_id: nil)
    expect(described_class.history.first.audited_changes).to eq(
      'restored' => false, 'super_admin' => super_admin.name,
      'changes' => [{ 'setting' => 'standard_hours', 'from' => 24, 'to' => 12 },
                    { 'setting' => 'events.inbound_call_unanswered', 'from' => 'opens_and_renews', 'to' => 'none' }]
    )
  end

  it 'refuses what Meta does not allow and saves nothing of the request' do
    values = { standard_hours: '48', free_entry_point_hours: '1.5', missing_time: 'x', automatic_control: 'talvez', show_window_info: '0',
               events: { agent_message: 'opens', outbound_call_unanswered: 'opens_and_renews', inbound_call_answered: 'x', other: 'none' } }

    expect(change.save(values, reason: 'a' * 256)).to be(false)

    expect(change.errors.to_a.map(&:first)).to match_array(
      %w[reason standard_hours free_entry_point_hours missing_time automatic_control events.agent_message events.outbound_call_unanswered
         events.inbound_call_answered events.other]
    )
    expect(InstallationConfig.find_by(name: settings::CONFIG_NAME)).to be_nil
    expect(described_class.history).to be_empty
  end

  it 'does not write to the history when nothing changed' do
    expect(change.save({ standard_hours: '24', events: { customer_message: 'opens_and_renews' } })).to be(true)

    expect(change).not_to be_changed
    expect(described_class.history).to be_empty
  end

  it 'does not change the settings when the history cannot be written' do
    allow(Audited::Audit).to receive(:create!).and_raise(ActiveRecord::StatementInvalid)

    expect { change.save({ standard_hours: '12' }) }.to raise_error(ActiveRecord::StatementInvalid)
    expect(settings.current.standard_duration).to eq(24.hours)
  end

  it 'restores the default settings and keeps the history' do
    change.save({ standard_hours: '12', call_events_enabled: '0' })
    expect(described_class.new(super_admin, nil).restore_defaults(reason: 'Voltar')).to be(true)

    expect(settings.current.values).to eq(settings::DEFAULTS)
    expect(described_class.history.map { |audit| audit.audited_changes['restored'] }).to eq([true, false])
  end
end

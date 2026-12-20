require 'rails_helper'

RSpec.describe Crm::Ai::DailyAuditJob do
  include ActiveJob::TestHelper

  let(:zone) { ActiveSupport::TimeZone['America/Sao_Paulo'] }

  def audit_on(run_at: '23:00')
    setting = create(:crm_ai_setting, :active)
    CrmAiAuditSetting.for!(setting.account).tap { |row| row.update!(enabled: true, run_at: run_at) }
  end

  it 'queues each account once a day, after its time, only with the audit and the CRM AI on' do
    due = audit_on
    audit_on(run_at: '23:45')
    CrmAiAuditSetting.for!(create(:crm_ai_setting, :active).account)
    CrmAiAuditSetting.for!(create(:crm_ai_setting).account).update!(enabled: true)

    travel_to zone.local(2026, 12, 20, 23, 15) do
      expect { described_class.perform_now }.to have_enqueued_job(Crm::Ai::DailyAuditAccountJob)
        .with(due.account_id, '2026-12-20').exactly(:once)
      expect { described_class.perform_now }.not_to have_enqueued_job(Crm::Ai::DailyAuditAccountJob)
    end
    expect(due.reload.last_run_on).to eq(Date.new(2026, 12, 20))
  end

  it 'runs the audit of the day as a background run' do
    account = create(:account)
    audit = instance_double(Crm::Ai::DailyAudit, perform: 0)
    allow(Crm::Ai::DailyAudit).to receive(:new).with(account, date: Date.new(2026, 12, 20)).and_return(audit)

    Crm::Ai::DailyAuditAccountJob.perform_now(account.id, '2026-12-20')

    expect(audit).to have_received(:perform).with(run: an_instance_of(CrmAiBackgroundRun))
    expect(CrmAiBackgroundRun.sole).to have_attributes(kind: 'daily_audit', account: account)
  end
end

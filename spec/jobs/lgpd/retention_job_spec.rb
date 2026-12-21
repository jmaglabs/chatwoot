require 'rails_helper'

RSpec.describe Lgpd::RetentionJob do
  it 'enqueues one job per account that turned retention on' do
    on = create(:account)
    on.update!(lgpd_retention_enabled: true)
    create(:account)

    expect { described_class.perform_now }.to have_enqueued_job(Lgpd::RetentionAccountJob).with(on.id).exactly(:once)
  end

  it 'does nothing when the account turned it off in the meantime' do
    account = create(:account)
    allow(Lgpd::Retention).to receive(:new)

    Lgpd::RetentionAccountJob.perform_now(account.id)

    expect(Lgpd::Retention).not_to have_received(:new)
  end
end

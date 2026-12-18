require 'rails_helper'

# Some jobs send the email inside a transaction that rolls back when the email fails.
RSpec.describe PlatformEmails::Audit do
  # Specs without a transaction may leave records of the emails they send.
  before { PlatformEmailDelivery.delete_all }

  def record
    described_class.record(kind: 'contact_import', state: :failed, recipients: ['ana@example.com'], source: :stack, error: Net::ReadTimeout.new)
  end

  def transaction(&)
    ActiveRecord::Base.transaction(requires_new: true, &)
  end

  it 'keeps one record when the transaction around the email rolls back' do
    expect do
      transaction do
        transaction do
          record
          raise Net::ReadTimeout
        end
      end
    end.to raise_error(Net::ReadTimeout)

    expect(PlatformEmailDelivery.sole).to have_attributes(state: 'failed', reason: 'timeout', attempts: 1)
  end

  it 'keeps one record when the transaction around the email commits' do
    transaction { transaction { record } }

    expect(PlatformEmailDelivery.sole).to have_attributes(state: 'failed', attempts: 1)
  end

  it 'writes nothing inside the transaction around the email, so an audit error does not break it' do
    allow(PlatformEmailDelivery).to receive(:upsert).and_raise(ActiveRecord::StatementInvalid)

    account = transaction do
      record
      expect(PlatformEmailDelivery).not_to have_received(:upsert)
      create(:account)
    end
    expect(PlatformEmailDelivery).to have_received(:upsert).once
    expect(Account.exists?(account.id)).to be(true)
  end

  it 'records the notice that a job sends while it holds a lock' do
    account = create(:account)
    admin = create(:user, account: account, role: :administrator)
    export = DataExports::CreationService.new(account: account, initiated_by: admin, options: {}).perform
    allow(AdministratorNotifications::AccountNotificationMailer).to receive(:delivery_method).and_return(:test)
    allow_any_instance_of(Mail::TestMailer).to receive(:deliver!).and_raise(Net::ReadTimeout) # rubocop:disable RSpec/AnyInstance

    with_modified_env(FRONTEND_URL: 'https://app.example.com', SMTP_ADDRESS: 'mail.env.test') do
      DataExports::ContactsJob.perform_now(export, export.active_run_id)
      PlatformEmailDelivery.delete_all
      job = DataExports::NotificationJob.new(export)
      2.times { expect { ActiveJob::Base.execute(job.serialize) }.to raise_error(Net::ReadTimeout) }
    end

    expect(PlatformEmailDelivery.sole).to have_attributes(kind: 'data_export', state: 'failed', reason: 'timeout', attempts: 2)
    expect(export.reload.notification_sent_at).to be_nil
  end
end

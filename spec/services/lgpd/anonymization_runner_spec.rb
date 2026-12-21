require 'rails_helper'

RSpec.describe Lgpd::AnonymizationRunner do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:contact) { create(:contact, account: account, name: 'Ana Fictícia') }
  let(:anonymization) { LgpdAnonymization.create!(account: account, contact_id: contact.id, reason: 'Pedido fictício', requested_by: admin) }

  it 'anonymizes, saves the counts and writes the audit log without the old data', :aggregate_failures do
    expect(described_class.new(anonymization, ip: '127.0.0.1').perform).to be(true)

    expect(anonymization.reload).to have_attributes(status: 'done', error_code: nil)
    expect(anonymization.counts).to include('profile' => 1)
    audit = Audited::Audit.where(auditable_type: 'Contact', auditable_id: contact.id, action: 'anonymize').sole
    expect(audit).to have_attributes(user: admin, comment: 'Pedido fictício', remote_address: '127.0.0.1')
    expect(audit.audited_changes.to_json).not_to include('Ana')
  end

  it 'does not run twice' do
    described_class.new(anonymization).perform

    expect(described_class.new(anonymization.reload).perform).to be(false)
  end

  it 'fails when the contact is gone' do
    contact.destroy!

    expect(described_class.new(anonymization).perform).to be(false)
    expect(anonymization.reload).to have_attributes(status: 'failed', error_code: 'contact_missing')
  end

  it 'marks the row as failed and raises on an error, and can start again' do
    allow(Lgpd::ContactAnonymizer).to receive(:new).and_raise(StandardError, 'falha fictícia')

    expect { described_class.new(anonymization).perform }.to raise_error(StandardError)
    expect(anonymization.reload).to have_attributes(status: 'failed', error_code: 'internal', restartable?: true)
  end
end

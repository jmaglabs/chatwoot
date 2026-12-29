require 'rails_helper'

RSpec.describe Companies::DeleteJob, type: :job do
  describe '#perform' do
    it 'unlinks contacts, clears company names, and deletes the company' do
      account = create(:account)
      company = create(:company, account: account, name: 'Acme')
      contact = create(:contact, account: account, company: company, additional_attributes: { 'company_name' => 'Acme', 'city' => 'Berlin' })
      other_contact = create(:contact, account: account, additional_attributes: { 'company_name' => 'Acme' })

      described_class.perform_now(company_id: company.id)

      expect { company.reload }.to raise_error(ActiveRecord::RecordNotFound)
      expect(contact.reload.company_id).to be_nil
      expect(contact.additional_attributes).to eq('city' => 'Berlin')
      expect(other_contact.reload.additional_attributes).to eq('company_name' => 'Acme')
    end

    it 'tells who deleted the company in the activity log' do
      account = create(:account)
      user = create(:user, account: account)
      company = create(:company, account: account, name: 'Acme')

      described_class.perform_now(company_id: company.id, user: user, remote_ip: '198.51.100.7')

      audit = Audited::Audit.find_by(auditable_type: 'Company', auditable_id: company.id, action: 'destroy')
      expect(audit).to have_attributes(user: user, remote_address: '198.51.100.7', audited_changes: { 'record_name' => 'Acme' })
    end
  end
end

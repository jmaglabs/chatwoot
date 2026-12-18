require 'rails_helper'

RSpec.describe BulkOperations::ProcessJob do
  let(:account) { create(:account) }
  let(:user) { create(:user, account: account, role: :administrator) }

  def start(type, items, action, labels: [])
    selection = BulkOperations::Selection.create!(account: account, user: user, type: type, ids: items.map(&:id))
    BulkOperations::Operation.create!(account: account, user: user, selection: selection, action: action, labels: labels)
  end

  def run(operation)
    perform_enqueued_jobs(only: described_class) { described_class.perform_later(account, operation.id) }
    operation.reload
  end

  def online(contact)
    allow(OnlineStatusTracker).to receive(:get_presence).and_call_original
    allow(OnlineStatusTracker).to receive(:get_presence).with(account.id, 'Contact', contact.id).and_return(true)
  end

  it 'goes on after a failure and says what was not deleted and why' do
    contacts = create_list(:contact, 4, account: account)
    online(contacts[0])
    allow(Contacts::DestroyService).to receive(:new).and_call_original
    allow(Contacts::DestroyService).to receive(:new).with(contacts[1]).and_raise(StandardError, 'boom')
    operation = start('Contact', contacts, 'delete')
    contacts[2].destroy!
    run(operation)

    expect(operation).to be_finished
    expect(operation.succeeded).to eq(1)
    expect(operation.failure_counts).to eq('online' => 1, 'error' => 1, 'not_found' => 1)
    expect(operation.failures).to contain_exactly(
      { 'id' => contacts[0].id, 'name' => contacts[0].name, 'reason' => 'online' },
      { 'id' => contacts[1].id, 'name' => contacts[1].name, 'reason' => 'error' },
      { 'id' => contacts[2].id, 'name' => nil, 'reason' => 'not_found' }
    )
    expect(account.contacts.ids).to contain_exactly(contacts[0].id, contacts[1].id)
  end

  it 'processes everything in small batches, once each' do
    stub_const('BulkOperations::ProcessJob::BATCH_SIZE', 2)
    contacts = create_list(:contact, 5, account: account)
    operation = run(start('Contact', contacts, 'delete'))

    expect(operation.succeeded).to eq(5)
    expect(operation.processed).to eq(5)
    expect(account.contacts).to be_empty
  end

  it 'deletes companies and keeps their contacts, without the link' do
    company = create(:company, account: account)
    contact = create(:contact, account: account, company: company)
    operation = run(start('Company', [company], 'delete'))

    expect(operation.succeeded).to eq(1)
    expect(Company.exists?(company.id)).to be(false)
    expect(contact.reload.company_id).to be_nil
  end

  it 'puts and takes labels, blocks and unblocks' do
    contact = create(:contact, account: account)
    contact.add_labels(['antiga'])

    run(start('Contact', [contact], 'add_labels', labels: ['nova']))
    expect(contact.reload.label_list).to contain_exactly('antiga', 'nova')
    run(start('Contact', [contact], 'remove_labels', labels: ['antiga']))
    expect(contact.reload.label_list).to contain_exactly('nova')
    run(start('Contact', [contact], 'block'))
    expect(contact.reload).to be_blocked
    run(start('Contact', [contact], 'unblock'))
    expect(contact.reload).not_to be_blocked
  end

  it 'never reaches another account' do
    stranger = create(:contact)
    selection = BulkOperations::Selection.new(account: account, user: user, id: 'x', type: 'Contact', item_ids: [stranger.id])
    operation = run(BulkOperations::Operation.create!(account: account, user: user, selection: selection, action: 'delete'))

    expect(Contact.exists?(stranger.id)).to be(true)
    expect(operation.failures).to eq([{ 'id' => stranger.id, 'name' => nil, 'reason' => 'not_found' }])
  end
end

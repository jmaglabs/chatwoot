# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Crm::Knowledge::SubjectFiler do
  let(:account) { create(:account) }
  let(:client) { instance_double(Crm::Ai::Client) }
  let!(:item) { create(:crm_knowledge_item, account: account, title: 'Entrega') }
  let!(:filed) { create(:crm_knowledge_item, account: account, subject: 'offer') }
  let!(:fact) { create(:crm_company_memory, account: account) }

  before { allow(Crm::AiTeam).to receive_messages(client: client, blocked_reason: nil) }

  def file_all(items: [item.id, filed.id], memories: [fact.id])
    described_class.new(account, item_ids: items, memory_ids: memories).perform
  end

  def says(subjects)
    content = { subjects: subjects.map { |ref, subject| { ref: ref, subject: subject } } }.to_json
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: content, usage: nil))
  end

  it 'files only what has no subject, without touching its text or date' do
    says("a#{item.id}" => 'support', "f#{fact.id}" => 'invented', "a#{filed.id}" => 'sales')
    date = item.reload.updated_at

    file_all

    expect(item.reload).to have_attributes(subject: 'support', title: 'Entrega')
    expect(item.updated_at).to eq(date)
    expect([filed.reload.subject, fact.reload.subject]).to eq(['offer', nil])
    expect(CrmAiBackgroundRun.sole).to have_attributes(kind: 'knowledge_subjects', items_processed: 2, items_created: 1)
  end

  it 'stops at the first refusal and does nothing without an AI ready' do
    stub_const("#{described_class}::BATCH", 1)
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.failure('unauthorized', usage: nil, refused: true))

    file_all
    allow(Crm::AiTeam).to receive(:blocked_reason).and_return(:disabled)
    file_all

    expect(client).to have_received(:chat).once
    expect(CrmAiBackgroundRun.count).to eq(1)
    expect(item.reload.subject).to be_nil
  end

  it 'is asked for what is new and came without a subject, never for what came from a file' do
    clear_enqueued_jobs

    create(:crm_knowledge_item, account: account, subject: 'sales')
    create(:crm_knowledge_item, account: account, file_name: 'manual.pdf')
    new_item = create(:crm_knowledge_item, account: account)

    expect(Crm::Knowledge::SubjectsJob).to have_been_enqueued.once
    expect(Crm::Knowledge::SubjectsJob).to have_been_enqueued.with(account.id, [new_item.id], [])
  end
end

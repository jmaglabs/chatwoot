# frozen_string_literal: true

require 'rails_helper'

RSpec.describe CrmKnowledgeFile do
  let(:account) { create(:account) }

  it 'is read in the background as soon as it is saved' do
    expect { create(:crm_knowledge_file, account: account) }.to have_enqueued_job(Crm::Knowledge::ReadFilesJob)
  end

  it 'takes the stored file and the pieces along when it is deleted' do
    file = create(:crm_knowledge_file, account: account, text: 'Trocas em 30 dias')
    blob = file.file.blob

    perform_enqueued_jobs(only: ActiveStorage::PurgeJob) { file.destroy! }

    expect(CrmKnowledgeChunk.count).to eq(0)
    expect(ActiveStorage::Blob.exists?(blob.id)).to be(false)
    expect(blob.service.exist?(blob.key)).to be(false)
  end

  it 'goes away with the account' do
    file = create(:crm_knowledge_file, account: account, text: 'Trocas em 30 dias')
    blob = file.file.blob

    perform_enqueued_jobs(only: ActiveStorage::PurgeJob) { account.destroy! }

    expect([described_class.count, CrmKnowledgeChunk.count]).to eq([0, 0])
    expect(blob.service.exist?(blob.key)).to be(false)
  end
end

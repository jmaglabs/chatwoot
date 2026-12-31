# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Crm::Knowledge::FileImport, :knowledge_files do
  let(:file) { create(:crm_knowledge_file) }

  def import
    described_class.new(file).perform
    file.reload
  end

  def reader_returns(result)
    allow(Crm::Knowledge::IsolatedReader).to receive(:new).and_return(instance_double(Crm::Knowledge::IsolatedReader, read: result))
  end

  it 'reads the stored file and saves its text in pieces, without any AI call' do
    file.file.attach(io: StringIO.new("Entrega em 5 dias.\n\n" * 200), filename: 'a.txt', identify: false)
    allow(Crm::Ai::Client).to receive(:new)

    expect(import).to have_attributes(status: 'review', failure: nil, read_attempts: 1, chars: 3_998)
    expect(file.topics_draft).to include('status' => 'working', 'next' => 0, 'topics' => [])
    expect(Crm::Knowledge::TopicsJob).to have_been_enqueued.with(file.id, file.topics_draft['token'])
    expect(file.chunks.count).to be > 3
    expect(file.chunks.pluck(:account_id).uniq).to eq([file.account_id])
    expect(file.text.length).to eq(3_998)
    expect(Crm::Ai::Client).not_to have_received(:new)
  end

  it 'keeps the reason when the file cannot be read' do
    reader_returns(error: 'scanned')

    expect(import).to have_attributes(status: 'failed', failure: 'scanned')
    expect(file.chunks).to be_empty
  end

  it 'tries again later on our failures, then gives up, and never logs the text' do
    allow(Crm::Knowledge::IsolatedReader).to receive(:new).and_raise(IOError, 'texto do arquivo')
    allow(Rails.logger).to receive(:error)

    expect(import).to have_attributes(status: 'reading', read_attempts: 1)
    import
    expect(import).to have_attributes(status: 'failed', failure: 'internal')
    expect(Rails.logger).to have_received(:error).with("[Crm::Knowledge::FileImport] file #{file.id}: IOError").exactly(3).times
  end

  it 'gives up on a file that stopped the process three times' do
    file.update!(read_attempts: 3)

    expect(import).to have_attributes(status: 'failed', failure: 'internal')
  end

  it 'does nothing when the file was deleted while it was read' do
    allow(Crm::Knowledge::IsolatedReader).to receive(:new) do
      CrmKnowledgeFile.find(file.id).destroy!
      instance_double(Crm::Knowledge::IsolatedReader, read: { text: 'oi' })
    end

    expect { described_class.new(file).perform }.not_to raise_error
    expect(CrmKnowledgeChunk.count).to eq(0)
  end
end

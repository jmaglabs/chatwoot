# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Crm::Knowledge::ReadFilesJob do
  it 'reads one file per run and calls the next' do
    first, second = create_list(:crm_knowledge_file, 2)
    clear_enqueued_jobs

    described_class.perform_now
    expect(first.reload.status).to eq('ready')
    expect(second.reload.status).to eq('reading')
    expect(described_class).to have_been_enqueued.once

    clear_enqueued_jobs
    described_class.perform_now
    expect(second.reload.status).to eq('ready')
    expect(described_class).not_to have_been_enqueued
  end

  it 'leaves the file to the run that is already reading' do
    file = create(:crm_knowledge_file)
    clear_enqueued_jobs
    Redis::LockManager.new.lock(described_class::LOCK, 1.minute)

    described_class.perform_now

    expect(file.reload.status).to eq('reading')
    expect(described_class).not_to have_been_enqueued
  ensure
    Redis::LockManager.new.unlock(described_class::LOCK)
  end

  it 'does not insist at once on a file that failed on our side' do
    create(:crm_knowledge_file)
    clear_enqueued_jobs
    allow(Crm::Knowledge::IsolatedReader).to receive(:new).and_raise(IOError)

    described_class.perform_now

    expect(described_class).not_to have_been_enqueued
  end
end

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Crm::Knowledge::Topics, :knowledge_files do
  let(:account) { create(:account) }
  let(:client) { instance_double(Crm::Ai::Client) }
  let(:text) { (1..8).map { |n| "Regra #{n}: #{'x' * 40}\n" }.join }
  let(:file) do
    create(:crm_knowledge_file, account: account, text: text).tap do |file|
      file.update!(status: 'review', topics_draft: described_class.new_draft)
    end
  end

  before do
    allow(Crm::AiTeam).to receive_messages(client: client, blocked_reason: nil)
  end

  def answer(*ranges)
    topics = ranges.map { |from, to| { title: "Regras #{from}", subject: 'policies', from: from, to: to } }
    Crm::Ai::Result.success(content: { topics: topics }.to_json, usage: nil)
  end

  def answers(*list)
    allow(client).to receive(:chat).and_return(*list)
  end

  def read
    Crm::Knowledge::TopicsJob.perform_now(file.id, file.reload.topics_draft['token'])
    file.reload.topics_draft
  end

  def run_of(draft)
    CrmAiBackgroundRun.find(draft['run_id'])
  end

  it 'separates the file with its own words, and changes nothing the agents read' do
    answers(answer([1, 4], [5, 8]))

    draft = read

    expect(draft).to include('status' => 'ready', 'next' => 8, 'total' => 8)
    expect(draft['topics'].pluck('title', 'subject')).to eq([['Regras 1', 'policies'], ['Regras 5', 'policies']])
    expect(draft['topics'].pluck('content').join("\n")).to eq(text.strip)
    expect(run_of(draft)).to have_attributes(kind: 'knowledge_topics', status: 'ok', items_processed: 1, items_created: 2)
    expect([CrmKnowledgeItem.count, file.status, file.text]).to eq([0, 'review', text])
  end

  describe 'a file read in more than one call' do
    before { stub_const('Crm::Knowledge::TopicLines::WINDOW', 200) }

    it 'goes on from where a failure stopped, without paying twice for a window' do
      answers(answer([1, 4]), Crm::Ai::Result.failure('server_error', usage: nil), answer([5, 8]))

      expect(read).to include('status' => 'working', 'next' => 4)
      failed = read
      expect(failed).to include('status' => 'failed', 'failure' => 'server_error', 'next' => 4)
      expect(run_of(failed)).to have_attributes(status: 'error', error_code: 'server_error', items_created: 1)

      expect(described_class.start(file)).to be(true)
      expect([read['status'], file.topics_draft['topics'].pluck('content').join("\n")]).to eq(['ready', text.strip])
      expect(client).to have_received(:chat).exactly(3).times
      expect(client).to have_received(:chat).with(hash_including(prompt: include('5| Regra 5'))).twice
    end

    it 'reads again, with what comes next, a topic that may not have ended' do
      answers(answer([1, 2], [3, 4]), answer([3, 6]), answer([7, 8]))

      expect(read).to include('next' => 2)
      expect(read).to include('next' => 6)
      expect(read).to include('status' => 'ready')
      expect(file.topics_draft['topics'].pluck('content').join("\n")).to eq(text.strip)
    end
  end

  it 'keeps the file when the answer cannot be read or leaves too much out' do
    { 'unreadable' => Crm::Ai::Result.success(content: 'Claro! Aqui vão os tópicos.', usage: nil),
      'incomplete' => answer([1, 2]) }.each do |failure, result|
      answers(result)
      file.update!(topics_draft: described_class.new_draft)

      expect(read).to include('status' => 'failed', 'failure' => failure, 'topics' => [])
      expect(file.text).to eq(text)
    end
  end

  it 'stops at once when the key is refused' do
    answers(Crm::Ai::Result.failure('unauthorized', usage: nil, refused: true))

    draft = read
    read

    expect(draft).to include('status' => 'failed', 'failure' => 'unauthorized')
    expect(run_of(draft).details).to include('stopped_unauthorized' => 1)
    expect(client).to have_received(:chat).once
  end

  it 'calls nothing without an AI ready, or after three tries on the same window' do
    allow(client).to receive(:chat)
    allow(Crm::AiTeam).to receive(:blocked_reason).and_return(:disabled)
    expect(read).to include('status' => 'failed', 'failure' => 'disabled')

    allow(Crm::AiTeam).to receive(:blocked_reason).and_return(nil)
    file.update!(topics_draft: described_class.new_draft.merge('attempts' => 3))
    expect(read).to include('status' => 'failed', 'failure' => 'internal')
    expect(client).not_to have_received(:chat)
  end

  it 'ignores a job of a separation that was cancelled or started again' do
    allow(client).to receive(:chat)
    token = file.topics_draft['token']
    described_class.discard(file)

    Crm::Knowledge::TopicsJob.perform_now(file.id, token)
    file.update!(topics_draft: described_class.new_draft)
    Crm::Knowledge::TopicsJob.perform_now(file.id, token)

    expect(client).not_to have_received(:chat)
  end

  it 'tries again later, without losing the job, while an older one still reads the file' do
    allow(client).to receive(:chat)
    token = file.topics_draft['token']
    lock = "crm_knowledge_topics:#{file.id}"
    Redis::LockManager.new.lock(lock, 1.minute)

    expect { Crm::Knowledge::TopicsJob.perform_now(file.id, token) }
      .to have_enqueued_job(Crm::Knowledge::TopicsJob).with(file.id, token)
    expect { Crm::Knowledge::TopicsJob.perform_now(file.id, 'old') }.not_to have_enqueued_job(Crm::Knowledge::TopicsJob)
    expect(client).not_to have_received(:chat)
    Redis::LockManager.new.unlock(lock)
  end

  it 'cuts a long title and numbers the parts of a long topic' do
    stub_const('CrmKnowledgeItem::MAX_CONTENT', 150)
    topics = [{ title: 'T' * 400, subject: 'nada', from: 1, to: 8 }]
    answers(Crm::Ai::Result.success(content: { topics: topics }.to_json, usage: nil))

    saved = read['topics']

    expect(saved.size).to be > 1
    expect(saved.map { |topic| topic['title'].length }.max).to be <= CrmKnowledgeItem::MAX_TITLE
    expect(saved.first['title']).to end_with("(1/#{saved.size})")
    expect(saved.pluck('subject').uniq).to eq([nil])
  end

  describe 'confirming' do
    let(:user) { create(:user, account: account, role: :administrator) }
    let(:ready) do
      answers(answer([1, 8]))
      read
    end

    def confirm
      Crm::Knowledge::TopicsConfirm.new(file, user: user, token: ready['token'], topics: [{ title: 'Regras', content: 'Texto.' }]).perform
    end

    it 'also gives the articles to the agent that had chosen the file only in its draft' do
      agent = create(:crm_ai_agent, account: account)
      agent.update_columns(draft: { 'knowledge_scope' => 'selected', 'knowledge_file_ids' => [file.id], 'knowledge_item_ids' => [] }) # rubocop:disable Rails/SkipsModelValidations

      item = confirm.sole

      expect(agent.reload.draft).to include('knowledge_file_ids' => [], 'knowledge_item_ids' => [item.id])
    end

    it 'also gives them to the agent that had chosen it in what is published, as a new version' do
      agent = create(:crm_ai_agent, account: account)
      agent.update_columns(knowledge_scope: 'selected', knowledge_file_ids: [file.id]) # rubocop:disable Rails/SkipsModelValidations

      item = confirm.sole

      expect(agent.reload).to have_attributes(knowledge_file_ids: [], knowledge_item_ids: [item.id])
      expect(agent.versions.newest_first.first.source).to eq('file_converted')
    end

    it 'keeps a file turned off turned off' do
      file.update!(active: false)

      expect(confirm.sole).to have_attributes(active: false, file_name: file.name)
      expect(CrmKnowledgeFile.where(id: file.id)).to be_empty
    end
  end
end

require 'rails_helper'

# Meta and the AI are always simulated: no reply goes to a real comment, no provider is called.
RSpec.describe Instagram::Comments::ReplyAllJob do
  include_context 'with CRM AI account key encryption'
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:channel) do
    create(:channel_instagram, account: account, auth_type: 'unified_login', instagram_id: 'ig-1', provider_name: 'minhaloja', expires_at: nil)
  end
  let(:inbox) { channel.inbox }
  let(:instagram_post) { create(:instagram_post, inbox: inbox) }
  let(:key) { create(:crm_ai_provider_key, account: account) }
  let(:main) { Crm::Ai::AccountProvider.new(account, provider: 'openai', model: 'gpt-6-luna', key: key) }
  let(:client) { instance_double(Crm::Ai::Client, blocked_reason: nil, provider: main) }
  let(:replies) { Instagram::Comments::ReplyAll.new(account, inbox: inbox) }
  let!(:agent) { InstagramCommentAgent.create!(account: account, enabled: true, instructions: 'Entregamos em todo o Brasil.') }
  let!(:published) { stub_reply }
  let(:asked) { [] }

  before do
    allow(Crm::Ai::Client).to receive(:new).and_return(client)
    ai_says
  end

  def stub_reply(status: 200, body: nil)
    sent = 0
    stub_request(:post, %r{/replies\z}).to_return do
      sent += 1
      { status: status, body: (body || { id: "reply-#{sent}" }).to_json, headers: { 'Content-Type' => 'application/json' } }
    end
  end

  def answer(topic: 'other', reply: 'Temos sim!')
    Crm::Ai::Result.success(content: { topic: topic, reply: reply }.to_json, usage: nil)
  end

  def ai_says
    allow(client).to receive(:chat) do |prompt:, system:, **|
      asked << { prompt: JSON.parse(prompt), system: system }
      block_given? ? yield(asked.size) : answer
    end
  end

  def comment(text = 'Vocês entregam?', **)
    create(:instagram_comment, instagram_post: instagram_post, text: text, **)
  end

  def comments(count)
    Array.new(count) { |index| comment("Pergunta #{index}") }
  end

  def reply_all(count = 100)
    run = replies.start!(count)
    perform_enqueued_jobs { described_class.perform_later(run.id) }
    run.reload
  end

  it 'replies each thread once, in batches, with one call each' do
    list = comments(12)

    run = reply_all
    expect(client).to have_received(:chat).exactly(12).times
    expect(published).to have_been_requested.times(12)
    expect(list.map { |item| item.reload.awaiting_reply? }).to all(be(false))
    expect(run).to have_attributes(status: 'ok', items_processed: 12, items_created: 12)
    expect(Instagram::Comments::ReplyAll.payload(run)).to include(total: 12, answered: 12, for_you: 0, failed: 0, stopped: nil)

    expect(replies.start!(100)).to be_nil
  end

  it 'never replies more than the person confirmed, nor what came after' do
    old = comments(4)
    run = replies.start!(3)
    late = comment('Chegou depois')
    perform_enqueued_jobs { described_class.perform_later(run.id) }

    expect(client).to have_received(:chat).exactly(3).times
    expect(late.reload).to have_attributes(ai_tried_at: nil, awaiting_reply?: true)
    expect(old.first.reload).to be_awaiting_reply
  end

  it 'sends one reply for the comments of a thread, to the newest, and tells the AI about all of them' do
    root = comment('Onde fica a loja?', external_id: 'root', commented_at: 2.hours.ago)
    newer = comment('E abre domingo?', external_id: 'newer', parent_external_id: 'root')

    reply_all

    expect(client).to have_received(:chat).once
    expect(asked.sole[:prompt]['comments']).to eq(['Onde fica a loja?', 'E abre domingo?'])
    expect(asked.sole[:system]).to include('Entregamos em todo o Brasil.')
    expect(a_request(:post, %r{/newer/replies})).to have_been_made.once
    expect([root, newer].map { |item| item.reload.awaiting_reply? }).to eq([false, false])
  end

  it 'leaves spam, offense and what the agent keeps for the team, without asking again' do
    list = comments(5)
    topics = %w[spam offense complaint price sensitive]
    ai_says { |call| answer(topic: topics[call - 1]) }

    run = reply_all

    expect(published).not_to have_been_requested
    expect(list.reverse.map { |item| item.reload.ai_note }).to eq(topics)
    expect(InstagramComment.needs_person.count).to eq(5)
    expect(Instagram::Comments::ReplyAll.payload(run)).to include(for_you: 5, waiting: 5, answered: 0, status: 'ok')
    expect(replies.estimate).to include(count: 0, comments: 0, left_out: 5)
  end

  it 'replies about price and complaint when the agent does not keep them' do
    agent.update!(team_topics: [])
    comment
    ai_says { answer(topic: 'price', reply: 'Custa R$ 10.') }

    reply_all

    expect(published).to have_been_requested.once
  end

  it 'leaves unsure answers, links and comments without text for a person' do
    unsure = comment('A')
    link = comment('B')
    blank = comment(nil)
    ai_says { |call| call == 1 ? answer(reply: 'Veja em http://exemplo.com') : answer(reply: '') }

    reply_all

    expect(published).not_to have_been_requested
    expect([unsure, link, blank].map { |item| item.reload.ai_note }).to eq(%w[unsure unsure no_text])
    expect(client).to have_received(:chat).twice
  end

  it 'goes on after a failure in the middle and does not call the AI again for it' do
    list = comments(8)
    ai_says { |call| call == 2 ? Crm::Ai::Result.failure('server_error', usage: nil) : answer }

    run = reply_all

    expect(client).to have_received(:chat).exactly(8).times
    expect(published).to have_been_requested.times(7)
    expect(list.reverse[1].reload).to have_attributes(ai_note: 'failed', awaiting_reply?: true)
    expect(run).to have_attributes(items_processed: 8, items_created: 7)
    expect(run.details['failed']).to eq(1)
  end

  it 'stops at the first refused key and keeps the thread for another time' do
    list = comments(7)
    ai_says { Crm::Ai::Result.failure('unauthorized', usage: nil, refused: true) }

    run = reply_all

    expect(client).to have_received(:chat).once
    expect(published).not_to have_been_requested
    expect(run.stopped_code).to eq('unauthorized')
    expect(run.finished_at).to be_present
    expect(list.map { |item| item.reload.ai_tried_at }).to all(be_nil)
  end

  it 'ends without a loop when the provider is missing' do
    comments(7)
    ai_says { Crm::Ai::Result.blocked(:provider_missing, usage: nil) }

    run = reply_all

    expect(client).to have_received(:chat).once
    expect(run.stopped_code).to eq('provider')
    expect(performed_jobs.pluck(:job).count(described_class)).to eq(1)
  end

  it 'waits and tries again when the provider asks to slow down, and gives up after a while' do
    comments(2)
    ai_says { Crm::Ai::Result.failure('rate_limited', usage: nil) }

    run = reply_all

    expect(client).to have_received(:chat).exactly(described_class::MAX_SLOW_DOWNS + 1).times
    expect(run.stopped_code).to eq('no_answer')
  end

  it 'stops when nothing answers many times in a row' do
    comments(15)
    ai_says { Crm::Ai::Result.failure('server_error', usage: nil) }

    run = reply_all

    expect(client).to have_received(:chat).exactly(Crm::Ai::FailureStreak::LIMIT).times
    expect(run.stopped_code).to eq('no_answer')
  end

  it 'stops at the ceiling of the cost' do
    comments(8)
    run = replies.start!(8)
    ai_says do
      create(:crm_ai_usage, account: account, background_run_id: run.id, cost_cents: run.details['cap_cents'])
      answer
    end
    perform_enqueued_jobs { described_class.perform_later(run.id) }

    expect(client).to have_received(:chat).once
    expect(run.reload.stopped_code).to eq('cost_cap')
  end

  it 'stops when an administrator says so, and does not send what was being written' do
    comments(8)
    ai_says do |call|
      replies.cancel! if call == 2
      answer
    end

    run = reply_all

    expect(client).to have_received(:chat).twice
    expect(published).to have_been_requested.once
    expect(run.stopped_code).to eq('cancelled')
    expect(InstagramComment.where(ai_note: InstagramComment::AI_WORKING)).to be_empty
  end

  it 'stops when the agent is turned off or the sending of the account is paused' do
    comments(8)
    ai_says do
      agent.update!(enabled: false)
      answer
    end

    run = reply_all

    expect(client).to have_received(:chat).once
    expect(run.stopped_code).to eq('off')
  end

  it 'does not send when a person answered while the AI wrote' do
    one = comment
    ai_says do
      one.update!(answered_at: Time.current)
      answer
    end

    run = reply_all

    expect(published).not_to have_been_requested
    expect(run).to have_attributes(items_processed: 1, items_created: 0)
    expect(one.reload.ai_note).to be_nil
  end

  it 'stops when the connection with Meta fell, keeping the thread for later' do
    stub_reply(status: 401, body: { error: { code: 190, message: 'expired' } })
    list = comments(3)

    run = reply_all

    expect(client).to have_received(:chat).once
    expect(run.stopped_code).to eq('network_disconnected')
    expect(list.map { |item| item.reload.ai_tried_at }).to all(be_nil)
  end

  it 'leaves for a person what Meta did not accept, and goes on' do
    stub_reply(status: 400, body: { error: { code: 100, message: 'no' } })
    list = comments(3)

    run = reply_all

    expect(client).to have_received(:chat).exactly(3).times
    expect(list.map { |item| item.reload.ai_note }).to all(eq('send_failed'))
    expect(run.details['failed']).to eq(3)
  end

  it 'does not call the AI for a person who does not take messages from it' do
    contact = create(:contact, account: account)
    create(:contact_inbox, contact: contact, inbox: inbox, source_id: 'person-1')
    create(:crm_contact_ai_block, contact: contact, account: account)
    one = comment

    reply_all

    expect(client).not_to have_received(:chat)
    expect(one.reload.ai_note).to eq('contact_blocked')
  end

  it 'leaves out a live, an anonymized person, what is on its way in an automation and a thread left for the team' do
    comment('live', live: true)
    comment('anônimo', from_external_id: "#{InstagramComment::ANONYMIZED_PREFIX}1")
    automated = comment('automação')
    automation = create(:instagram_comment_automation, inbox: inbox)
    InstagramCommentAutomationRun.create!(account: account, automation: automation, instagram_comment: automated, person_external_id: 'person-1')
    comment('já é da equipe', external_id: 'team', ai_note: 'complaint', ai_tried_at: 1.hour.ago)
    comment('mais um na mesma conversa', parent_external_id: 'team')

    expect(replies.estimate).to include(count: 0)
    expect(replies.start!(10)).to be_nil
  end

  it 'never replies a thread where an automation sent without hearing back from the network' do
    automation = create(:instagram_comment_automation, inbox: inbox)
    attrs = { account: account, automation: automation, finished_at: Time.current }
    unconfirmed = comment('sem confirmação', external_id: 'unconfirmed')
    InstagramCommentAutomationRun.create!(**attrs, instagram_comment: unconfirmed, person_external_id: 'person-1', error_code: 'no_answer')
    comment('mais um na mesma conversa', parent_external_id: 'unconfirmed')
    refused = comment('recusado')
    InstagramCommentAutomationRun.create!(**attrs, instagram_comment: refused, person_external_id: 'person-2', error_code: 'refused')

    expect(replies.estimate).to include(count: 1, comments: 1, left_out: 2)
    reply_all
    expect(published).to have_been_requested.once
    expect(refused.reload).not_to be_awaiting_reply
    expect(unconfirmed.reload).to have_attributes(ai_tried_at: nil, awaiting_reply?: true)
  end

  it 'starts only one run at a time, and none with the agent off' do
    comments(2)
    expect(replies.start!(2)).to be_present
    expect(replies.start!(2)).to be_nil

    replies.cancel!
    agent.update!(enabled: false)
    again = Instagram::Comments::ReplyAll.new(account, inbox: inbox)
    expect(again.start!(2)).to be_nil
    expect(again.problem).to eq('agent_off')
  end
end

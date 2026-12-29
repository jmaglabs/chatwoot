require 'rails_helper'

# The calls in the daily audit. Every AI call is a stub: no provider is called.
RSpec.describe Crm::Ai::DailyAuditCalls do
  include_context 'with Twilio voice encryption'

  let(:account) { create(:account, locale: 'pt_BR') }
  let(:date) { Date.new(2026, 12, 19) }
  let(:day) { Time.find_zone('America/Sao_Paulo').local(2026, 12, 19, 14) }
  let(:attendant) { create(:user, account: account, role: :agent) }
  let(:client) { instance_double(Crm::Ai::Client) }
  let(:transcriber) { instance_double(Crm::Ai::Transcriber) }
  let(:conversation) { create(:conversation, account: account) }
  let(:run) { CrmAiBackgroundRun.create!(account: account, kind: 'daily_audit', status: 'running', started_at: Time.current) }
  let!(:setting) { CrmAiAuditSetting.for!(account).tap { |row| row.update!(enabled: true) } }
  let!(:curator) { create(:crm_ai_setting, :active, account: account) }

  before do
    allow(Crm::Ai::Client).to receive_messages(new: client, account_blocked_reason: nil)
    allow(client).to receive(:chat).and_return(answer)
    allow(Crm::Ai::Transcriber).to receive(:new).and_return(transcriber)
    allow(transcriber).to receive(:call).and_return(heard)
  end

  def answer
    criterion = CrmAiAuditCriterion.where(account_id: account.id).ordered.first
    Crm::Ai::Result.success(content: { scores: { criterion.id.to_s => 8 }, summary: 'Boa ligação.', improvement: '', excerpt: '' }.to_json,
                            usage: nil)
  end

  def heard(text = 'Bom dia. Quero saber do meu pedido.')
    Crm::Ai::Result.success(content: text, usage: nil)
  end

  def failure(code, **)
    Crm::Ai::Result.failure(code, usage: nil, **)
  end

  def recorded_call
    call = WhatsappVoiceCall.create!(account: account, inbox: conversation.inbox, conversation: conversation, agent: attendant,
                                     status: 'completed', provider_call_id: "wacid.#{SecureRandom.hex(4)}", created_at: day,
                                     duration_seconds: 60, details: { 'recording' => { 'status' => 'ready' } })
    call.recording.attach(io: file_fixture('audio/tone.ogg').open, filename: 'call.ogg', content_type: 'audio/ogg', identify: false)
    call
  end

  def ai_call(agent)
    inbox = create(:channel_twilio_voice, account: account).inbox
    talk = create(:conversation, account: account, inbox: inbox)
    create(:twilio_voice_call, inbox: inbox, conversation: talk, status: 'completed', created_at: day,
                               details: { 'ai' => { 'started_at' => day.to_i, 'agent_id' => agent.id } }).tap do |call|
      create(:message, account: account, inbox: inbox, conversation: talk, private: true, message_type: :outgoing,
                       source_id: "#{TwilioVoice::Ai::Finisher::NOTE_SOURCE_PREFIX}#{call.id}",
                       content: "Ligação\n\nIA: Bom dia!\nCliente: Oi, sou eu.")
    end
  end

  def audit(**)
    Crm::Ai::DailyAudit.new(account, date: date).perform(**)
  end

  it 'transcribes the recording of a call without a transcript and rates it' do
    call = recorded_call

    expect(audit(run: run)).to eq(1)

    expect(CrmAiAuditReview.sole).to have_attributes(subject: call, channel: 'call', handled_by: 'human', agent_id: attendant.id,
                                                     status: 'rated', score: 8, conversation: conversation)
    expect(client).to have_received(:chat).with(hash_including(prompt: include('Quero saber do meu pedido.')))
    expect(audit).to eq(0)
    expect(transcriber).to have_received(:call).once
  end

  it 'rates the AI agent in a phone call it took to the end, only when the audit rates the AI' do
    agent = create(:crm_ai_agent, account: account)
    call = ai_call(agent)
    setting.update!(audience: 'humans')
    expect(audit).to eq(0)

    setting.update!(audience: 'both')
    expect(audit).to eq(1)

    expect(CrmAiAuditReview.sole).to have_attributes(subject: call, handled_by: 'ai', crm_ai_agent_id: agent.id, agent_id: nil, status: 'rated')
    expect(client).to have_received(:chat).with(hash_including(prompt: include('AI agent: Bom dia!', 'Customer: Oi, sou eu.')))
    expect(transcriber).not_to have_received(:call)
  end

  it 'rates a call saved before without a text, now that it has a recording, and leaves a final reason alone' do
    call = recorded_call
    silent = recorded_call
    [[call, {}], [silent, { 'reason' => 'no_speech' }]].each do |subject, data|
      create(:crm_ai_audit_review, account: account, subject: subject, channel: 'call', status: 'no_transcript', score: nil,
                                   report_date: date, call_data: data)
    end

    expect(audit).to eq(1)

    expect(CrmAiAuditReview.find_by(subject: call)).to have_attributes(status: 'rated', score: 8)
    expect(CrmAiAuditReview.find_by(subject: silent)).to have_attributes(status: 'no_transcript')
    expect(transcriber).to have_received(:call).once
  end

  it 'keeps the data and the reason of a recording that gives no text, without a rating' do
    recorded_call
    recorded_call
    calls = 0
    allow(transcriber).to receive(:call) { (calls += 1) == 1 ? heard('') : raise(Crm::Ai::MediaError, 'audio_unsupported') }

    audit(run: run)

    reviews = CrmAiAuditReview.order(:subject_id)
    expect(reviews.map(&:status)).to eq(%w[no_transcript no_transcript])
    expect(reviews.map { |review| review.call_data['reason'] }).to eq(%w[no_speech audio_unsupported])
    expect(client).not_to have_received(:chat)
  end

  it 'reads more calls than a batch once each, with a failure in the middle' do
    5.times { recorded_call }
    results = [heard, failure('provider_error'), heard, heard, heard]
    allow(transcriber).to receive(:call) { results.shift }

    rounds = 0
    loop do
      reading = Crm::Ai::DailyAudit.new(account, date: date)
      reading.perform(run: run, batch: 2)
      break unless reading.more?
      raise 'never ends' if (rounds += 1) > 10
    end

    expect(transcriber).to have_received(:call).exactly(5).times
    expect(client).to have_received(:chat).exactly(4).times
    expect(CrmAiAuditReview.group(:status).count).to eq('rated' => 4, 'error' => 1)
  end

  it 'does not pay for the recording again when the rating failed' do
    recorded_call
    allow(client).to receive(:chat).and_return(failure('provider_error'), answer)

    audit
    audit

    expect(CrmAiAuditReview.sole.status).to eq('rated')
    expect(transcriber).to have_received(:call).once
  end

  it 'asks a key that refuses audio once, rates the calls that have a text and leaves the others for later' do
    3.times { recorded_call }
    ai_call(create(:crm_ai_agent, account: account))
    allow(transcriber).to receive(:call).and_return(failure('auth_error', refused: true))

    2.times { audit(run: run, batch: 2) }

    expect(transcriber).to have_received(:call).once
    expect(CrmAiAuditReview.group(:channel, :status).count).to eq(%w[call error] => 3, %w[call rated] => 1)
    expect(run.details).to include(described_class::AUDIO_REFUSED => date.iso8601)
  end

  it 'stops at the first call when the AI of the account is blocked' do
    3.times { recorded_call }
    allow(transcriber).to receive(:call).and_return(Crm::Ai::Result.blocked(:provider_missing, usage: nil))

    audit(run: run)

    expect(transcriber).to have_received(:call).once
    expect(CrmAiAuditReview.count).to eq(0)
  end

  it 'counts a transcribed call once in the daily limit' do
    3.times { recorded_call }
    curator.update!(self_learning_daily_limit: 2)

    expect(audit(run: run)).to eq(2)
    expect(transcriber).to have_received(:call).twice
  end
end

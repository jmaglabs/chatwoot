require 'rails_helper'

RSpec.describe Reports::CallsOverview do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:ana) { create(:user, account: account, name: 'Ana', display_name: 'Ana') }
  let(:bia) { create(:user, account: account, name: 'Bia', display_name: 'Bia') }

  def overview(**)
    described_class.new(account: account, time_zone: 'America/Sao_Paulo', **).perform
  end

  # A call of the account; `duration` makes it answered.
  def call(status:, duration: nil, created_at: 1.day.ago, owner: account, **attributes)
    WhatsappVoiceCall.create!(account: owner, inbox: owner == account ? inbox : create(:inbox, account: owner),
                              provider_call_id: SecureRandom.uuid, status: status, created_at: created_at,
                              answered_at: duration && (created_at + 10.seconds), duration_seconds: duration, **attributes)
  end

  it 'explains an account that never had a call' do
    result = overview

    expect(result[:ever]).to be(false)
    expect(result[:totals]).to include(calls: 0, answer_rate: nil, avg_duration: nil, total_duration: 0)
  end

  it 'counts received and made calls, answered, missed, rejected and failed, and the talk time' do
    call(status: 'completed', agent: ana, duration: 120)
    call(status: 'completed', agent: ana, duration: 60)
    call(status: 'missed')
    call(status: 'rejected', agent: bia)
    call(status: 'completed', direction: 'outbound', agent: bia, duration: 300)
    call(status: 'missed', direction: 'outbound', agent: bia)
    call(status: 'failed', direction: 'outbound', agent: bia)
    call(status: 'ringing', created_at: 10.seconds.ago)
    call(status: 'completed', duration: 999, created_at: 40.days.ago)
    call(status: 'completed', duration: 999, owner: create(:account))

    result = overview

    expect(result[:ever]).to be(true)
    expect(result[:totals]).to eq(calls: 8, inbound: 5, outbound: 3, answered: 3, missed: 2, rejected: 1, failed: 1,
                                  answer_rate: 42.9, avg_duration: 160, total_duration: 480, live_now: 1)
    expect(result[:inbound]).to eq(calls: 5, answered: 2, missed: 1, rejected: 1)
    expect(result[:outbound]).to eq(calls: 3, answered: 1, missed: 1, rejected: 0)
  end

  it 'leaves a call in progress out of the answer rate, never above 100%' do
    call(status: 'completed', duration: 60)
    call(status: 'missed')
    call(status: 'in_progress', created_at: 1.minute.ago, answered_at: 30.seconds.ago)
    call(status: 'in_progress', created_at: 2.minutes.ago, answered_at: 1.minute.ago)

    totals = overview[:totals]

    expect(totals).to include(calls: 4, answered: 3, answer_rate: 50.0, live_now: 2)
  end

  it 'shows each agent who took or made calls' do
    call(status: 'completed', agent: ana, duration: 120)
    call(status: 'completed', agent: ana, duration: 60)
    call(status: 'completed', direction: 'outbound', agent: bia, duration: 300)
    call(status: 'missed', direction: 'outbound', agent: bia)
    call(status: 'rejected', agent: bia)
    call(status: 'missed')

    expect(overview[:agents]).to eq([
                                      { id: bia.id, name: 'Bia', calls: 3, answered: 1, outbound: 2, total_duration: 300, avg_duration: 300 },
                                      { id: ana.id, name: 'Ana', calls: 2, answered: 2, outbound: 0, total_duration: 180, avg_duration: 90 }
                                    ])
  end

  it 'fills every day of the period in the account time zone' do
    call(status: 'missed', created_at: Time.zone.now.beginning_of_hour)
    call(status: 'completed', direction: 'outbound', duration: 30, created_at: Time.zone.now.beginning_of_hour)

    daily = overview(days: 7)[:daily]

    expect(daily.size).to eq(7)
    expect(daily.sum { |day| day[:inbound] }).to eq(1)
    expect(daily.sum { |day| day[:outbound] }).to eq(1)
    expect(daily.sum { |day| day[:missed] }).to eq(1)
  end

  context 'with "Ligação (Twilio)" inboxes' do
    include_context 'with Twilio voice encryption'

    it 'counts Twilio calls together with WhatsApp calls' do
      voice_inbox = create(:channel_twilio_voice, account: account).inbox
      call(status: 'completed', agent: ana, duration: 60)
      create(:twilio_voice_call, inbox: voice_inbox, status: 'completed', agent: ana, answered_at: 1.day.ago,
                                 duration_seconds: 120, created_at: 1.day.ago)
      create(:twilio_voice_call, inbox: voice_inbox, direction: 'outbound', status: 'missed', agent: bia, created_at: 1.day.ago)
      create(:twilio_voice_call, status: 'completed', answered_at: 1.day.ago, duration_seconds: 999)

      result = overview

      expect(result[:ever]).to be(true)
      expect(result[:totals]).to include(calls: 3, inbound: 2, outbound: 1, answered: 2, missed: 1, total_duration: 180)
      expect(result[:agents].find { |row| row[:name] == 'Ana' }).to include(calls: 2, answered: 2)
    end

    it 'counts the calls of each path of keys of the menu' do
      voice_inbox = create(:channel_twilio_voice, account: account).inbox
      sales = [{ 'digit' => '1', 'label' => 'Vendas', 'menu_id' => 1 }]
      menu_call = lambda do |status:, choices: nil, outcome: nil, answered: false|
        create(:twilio_voice_call, inbox: voice_inbox, status: status, created_at: 1.day.ago, answered_at: answered ? 1.day.ago : nil,
                                   details: { 'menu' => { 'choices' => choices, 'outcome' => outcome }.compact })
      end
      menu_call.call(status: 'completed', choices: sales, answered: true)
      menu_call.call(status: 'missed', choices: sales)
      menu_call.call(status: 'missed', choices: sales + [{ 'digit' => '2', 'label' => 'Recado' }], outcome: 'voicemail')
      menu_call.call(status: 'completed', choices: [{ 'digit' => '3', 'label' => 'Plantão' }], outcome: 'forwarded', answered: true)
      menu_call.call(status: 'missed')
      create(:twilio_voice_call, inbox: voice_inbox, status: 'completed', created_at: 1.day.ago)

      expect(overview[:menu_options]).to eq([
                                              { path: '1 · Vendas', calls: 2, answered: 1, missed: 1, voicemail: 0, forwarded: 0 },
                                              { path: '1 · Vendas › 2 · Recado', calls: 1, answered: 0, missed: 1, voicemail: 1,
                                                forwarded: 0 },
                                              { path: '3 · Plantão', calls: 1, answered: 1, missed: 0, voicemail: 0, forwarded: 1 },
                                              { path: nil, calls: 1, answered: 0, missed: 1, voicemail: 0, forwarded: 0 }
                                            ])
    end
  end
end

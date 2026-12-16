require 'rails_helper'

RSpec.describe Crm::Outbound::Scheduler do
  # 2026-12-16 is a Wednesday (wday 3).
  let(:now) { Time.utc(2026, 12, 16, 12, 0, 0) }
  let(:conversation) { create(:conversation) }
  let(:inbox) { conversation.inbox }
  let(:guard) { create(:crm_send_guard, inbox: inbox, timezone: 'UTC') }

  def scheduler(at: now, rng: Random, exclude_id: nil)
    described_class.new(guard.reload, now: at, rng: rng, exclude_id: exclude_id)
  end

  def outbound(status:, at:)
    attributes = { conversation: conversation, status: status, scheduled_at: at }
    attributes[:sent_at] = at if status == :sent
    create(:crm_outbound_message, attributes)
  end

  describe 'interval and random delay' do
    it 'plans the first bubble now and spaces the next ones by the minimum interval' do
      guard.update!(min_interval_seconds: 60)

      expect(scheduler.plan(3)).to eq([now, now + 60.seconds, now + 120.seconds])
    end

    it 'counts the interval from the last bubble sent in the inbox' do
      guard.update!(min_interval_seconds: 60)
      outbound(status: :sent, at: now - 20.seconds)

      expect(scheduler.plan(1)).to eq([now + 40.seconds])
    end

    it 'counts the interval from bubbles still queued in the inbox' do
      guard.update!(min_interval_seconds: 30)
      outbound(status: :queued, at: now + 5.minutes)

      expect(scheduler.plan(1)).to eq([now + 5.minutes + 30.seconds])
    end

    it 'ignores cancelled, failed and skipped bubbles' do
      guard.update!(min_interval_seconds: 60)
      %i[cancelled failed skipped].each { |status| outbound(status: status, at: now + 10.minutes) }

      expect(scheduler.plan(1)).to eq([now])
    end

    it 'adds a random delay within the configured bounds' do
      guard.update!(min_interval_seconds: 60, random_delay_min_seconds: 5, random_delay_max_seconds: 10)
      rng = class_double(Random)
      allow(rng).to receive(:rand).with(5..10).and_return(7, 10)

      expect(scheduler(rng: rng).plan(2)).to eq([now + 7.seconds, now + 7.seconds + 60.seconds + 10.seconds])
    end

    it 'keeps real random delays inside the bounds' do
      guard.update!(random_delay_min_seconds: 3, random_delay_max_seconds: 4)

      delays = Array.new(20) { scheduler.plan(1).first - now }

      expect(delays).to all(be_between(3, 4))
    end
  end

  describe 'sending window' do
    it 'moves a bubble after the window to the next day start' do
      guard.update!(window_start: '08:00', window_end: '11:00')

      expect(scheduler.plan(1)).to eq([Time.utc(2026, 12, 17, 8, 0)])
    end

    it 'keeps a bubble inside the window' do
      guard.update!(window_start: '08:00', window_end: '18:00')

      expect(scheduler.plan(1)).to eq([now])
    end

    it 'skips days of the week that are not allowed' do
      guard.update!(window_start: '08:00', window_end: '18:00', window_days: [1, 2, 3, 4, 5])
      friday_evening = Time.utc(2026, 12, 18, 19, 0)

      expect(scheduler(at: friday_evening).plan(1)).to eq([Time.utc(2026, 12, 21, 8, 0)])
    end

    it 'restricts week days even without hours' do
      guard.update!(window_days: [5])

      expect(scheduler.plan(1)).to eq([Time.utc(2026, 12, 18, 0, 0)])
    end

    it 'supports a window that crosses midnight, belonging to the day it starts' do
      guard.update!(window_start: '22:00', window_end: '06:00', window_days: [3])
      sched = scheduler

      expect(sched.window_open?(Time.utc(2026, 12, 16, 23, 0))).to be(true)
      expect(sched.window_open?(Time.utc(2026, 12, 17, 3, 0))).to be(true)
      expect(sched.window_open?(Time.utc(2026, 12, 17, 6, 0))).to be(false)
      expect(sched.window_open?(Time.utc(2026, 12, 17, 23, 0))).to be(false)
      expect(sched.plan(1)).to eq([Time.utc(2026, 12, 16, 22, 0)])
      expect(scheduler(at: Time.utc(2026, 12, 17, 22, 30)).plan(1)).to eq([Time.utc(2026, 12, 23, 22, 0)])
    end

    it 'uses the guard time zone' do
      guard.update!(timezone: 'America/Sao_Paulo', window_start: '09:00', window_end: '18:00')
      eight_local = Time.utc(2026, 12, 16, 11, 0)

      expect(scheduler(at: eight_local).plan(1)).to eq([Time.utc(2026, 12, 16, 12, 0)])
    end

    it 'falls back to the account reporting time zone, then São Paulo' do
      guard.update!(timezone: nil)
      expect(guard.effective_timezone).to eq('America/Sao_Paulo')

      inbox.account.update!(reporting_timezone: 'Europe/Lisbon')
      expect(guard.reload.effective_timezone).to eq('Europe/Lisbon')
    end
  end

  describe 'caps' do
    it 'waits for the oldest bubble of the last hour to fall out when the hourly cap is reached' do
      guard.update!(hourly_cap: 2)
      outbound(status: :sent, at: now - 50.minutes)
      outbound(status: :sent, at: now - 10.minutes)

      expect(scheduler.plan(1)).to eq([now + 10.minutes])
    end

    it 'counts queued and newly planned bubbles for the daily cap' do
      guard.update!(daily_cap: 3)
      outbound(status: :queued, at: now - 1.hour)

      expect(scheduler.plan(3)).to eq([now, now, now - 1.hour + 1.day])
    end

    it 'combines caps with the window' do
      guard.update!(hourly_cap: 1, window_start: '08:00', window_end: '12:30')
      outbound(status: :sent, at: now - 10.minutes)

      expect(scheduler.plan(1)).to eq([Time.utc(2026, 12, 17, 8, 0)])
    end
  end

  describe '#allowed_now?' do
    it 'is false outside the window' do
      guard.update!(window_start: '08:00', window_end: '11:00')

      expect(scheduler.allowed_now?).to be(false)
    end

    it 'is false when the sent bubbles reached a cap' do
      guard.update!(hourly_cap: 1)
      outbound(status: :sent, at: now - 5.minutes)

      expect(scheduler.allowed_now?).to be(false)
    end

    it 'does not count queued bubbles nor the excluded one' do
      guard.update!(hourly_cap: 1)
      row = outbound(status: :queued, at: now - 5.minutes)
      outbound(status: :queued, at: now - 4.minutes)

      expect(scheduler(exclude_id: row.id).allowed_now?).to be(true)
    end
  end
end

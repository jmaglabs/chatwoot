require 'rails_helper'

RSpec.describe Imap::ConnectionLimit do
  let(:inbox) { create(:channel_email, :imap_email).inbox }
  let(:limit) { described_class.new(inbox) }

  after { Redis::Alfred.delete(format(described_class::KEY, inbox_id: inbox.id)) }

  def webmail_sessions(count, connection_limit = limit)
    Array.new(count) { connection_limit.take_for_webmail(20) }
  end

  it 'leaves one session of the inbox free for the email fetch' do
    expect(webmail_sessions(4)).to all(be_present)
    expect(limit.take_for_webmail(20)).to be_nil
    expect(limit.take_for_fetch(300)).to be_present
    expect(limit.take_for_webmail(20)).to be_nil
  end

  it 'counts the email fetch that is running' do
    limit.take_for_fetch(300)

    expect(webmail_sessions(5).compact.size).to eq(4)
  end

  it 'gives the session back when it is released' do
    sessions = webmail_sessions(4)

    limit.release(sessions.first)

    expect(limit.take_for_webmail(20)).to be_present
    expect(limit.take_for_webmail(20)).to be_nil
  end

  it 'stops counting a session nobody released' do
    travel_to(Time.zone.parse('2026-12-16 13:00:00')) { webmail_sessions(4) }

    travel_to(Time.zone.parse('2026-12-16 13:00:19')) { expect(limit.take_for_webmail(20)).to be_nil }
    travel_to(Time.zone.parse('2026-12-16 13:00:21')) { expect(limit.take_for_webmail(20)).to be_present }
  end

  it 'counts each inbox apart' do
    other = described_class.new(create(:channel_email, :imap_email).inbox)
    webmail_sessions(4)

    expect(other.take_for_webmail(20)).to be_present
  ensure
    Redis::Alfred.delete(other.instance_variable_get(:@key)) if other
  end

  it 'limits nothing when Redis is away' do
    allow(Redis::Alfred).to receive(:with).and_raise(Redis::CannotConnectError)

    expect(webmail_sessions(6)).to all(be_present)
    expect(limit.take_for_fetch(300)).to be_present
    expect { limit.release('webmail:1') }.not_to raise_error
  end
end

require 'rails_helper'

# The whole path, from the job of every minute to the saved messages, against a mail server on a
# local port that refuses the account for a while.
RSpec.describe Inboxes::FetchImapEmailsJob do
  let(:server) { FakeImapServer.new }
  let(:channel) { create(:channel_email, **server.channel_attributes) }
  let(:inbox) { channel.inbox }

  after do
    server.stop
    Webmail::SyncStatus.clear(inbox)
  end

  # What the scheduler does: one job a minute.
  def fetch_every_minute(from, to)
    time = Time.zone.parse(from)
    while time <= Time.zone.parse(to)
      travel_to(time) { described_class.perform_now(channel) }
      time += 1.minute
    end
  end

  def saved(message_id)
    inbox.messages.where(source_id: message_id).count
  end

  it 'signs in less often while the server refuses, and loses or repeats no email' do
    first = server.add_email(date: Time.zone.parse('2027-03-02 09:59:00'))
    fetch_every_minute('2027-03-02 10:00:05', '2027-03-02 10:00:05')
    expect(saved(first)).to eq(1)

    server.replies['SELECT'] = 'BAD Not connected.'
    second = server.add_email(date: Time.zone.parse('2027-03-02 10:10:00'))
    fetch_every_minute('2027-03-02 10:01:05', '2027-03-02 10:40:05')
    # 10:01, 10:03, 10:07, 10:15 and 10:30, instead of the 40 sign ins of a fetch every minute.
    expect(server.sessions).to eq(1 + 5)
    expect(Webmail::SyncStatus.for(inbox)).to include(error: 'server', next_attempt_at: Time.zone.parse('2027-03-02 11:00:00').to_i)

    server.replies.clear
    fetch_every_minute('2027-03-02 10:41:05', '2027-03-02 11:05:05')

    # 11:00 and, as it worked, every minute again. No session is left open.
    expect([server.sessions, server.open_sessions]).to eq([1 + 5 + 6, 0])
    expect([saved(first), saved(second)]).to eq([1, 1])
    expect(Webmail::SyncStatus.for(inbox)).to include(error: nil, next_attempt_at: nil)
    expect(channel.reauthorization_required?).to be(false)
  end

  # The fetch reads the emails dated from the day before. A wait that ended after midnight would
  # move that date a day forward and skip emails that a fetch of every minute would have read.
  it 'still reads the emails of the day before when the server comes back in the last minutes of the day' do
    day_before = server.add_email(date: Time.zone.parse('2027-03-01 23:45:00'))
    same_day = server.add_email(date: Time.zone.parse('2027-03-02 23:30:00'))
    server.replies['AUTHENTICATE'] = 'NO AUTHENTICATE failed.'

    fetch_every_minute('2027-03-02 22:11:05', '2027-03-02 23:57:05')
    # 22:11, 22:13, 22:17, 22:25, 22:40, 23:10, 23:40, and from 23:55 every minute.
    expect(server.sessions).to eq(7 + 3)
    expect([saved(day_before), saved(same_day)]).to eq([0, 0])

    server.replies.clear
    fetch_every_minute('2027-03-02 23:58:05', '2027-03-03 00:03:05')

    expect([saved(day_before), saved(same_day)]).to eq([1, 1])
    expect(server.sessions).to eq(7 + 3 + 6)
    expect(server.open_sessions).to eq(0)
  end
end

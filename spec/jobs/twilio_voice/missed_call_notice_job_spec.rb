require 'rails_helper'

RSpec.describe TwilioVoice::MissedCallNoticeJob do
  include_context 'with Twilio voice encryption'

  let(:account) { create(:account) }
  let(:inbox) { create(:channel_twilio_voice, account: account).inbox }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:member) { create(:user, account: account, role: :agent) }
  let(:outsider) { create(:user, account: account, role: :agent) }
  let(:call) do
    create(:twilio_voice_call, inbox: inbox, conversation: conversation, contact: conversation.contact, status: 'missed', ended_at: Time.current)
  end

  before do
    outsider
    create(:inbox_member, inbox: inbox, user: member)
  end

  it 'tells the inbox members once about a received call nobody answered' do
    2.times { described_class.perform_now(call.id) }

    expect(member.notifications.count).to eq(1)
    expect(member.notifications.last).to have_attributes(notification_type: 'voice_call_missed', primary_actor: conversation, secondary_actor: call)
    expect(outsider.notifications.count).to eq(0)
  end

  it 'tells only the members whose role sees Ligações and opens the conversation' do
    roles = {
      with_calls: %w[conversation_manage call_view],
      without_calls: %w[conversation_manage],
      only_their_own: %w[conversation_participating_manage call_view]
    }
    people = roles.transform_values do |permissions|
      user = create(:user, account: account, role: :agent)
      user.account_users.find_by(account: account).update!(custom_role: create(:custom_role, account: account, permissions: permissions))
      create(:inbox_member, inbox: inbox, user: user)
      user
    end

    described_class.perform_now(call.id)

    expect(people.transform_values { |user| user.notifications.count }).to eq(with_calls: 1, without_calls: 0, only_their_own: 0)
    expect(member.notifications.count).to eq(1)
  end

  it 'stays quiet for answered calls, calls the team made and calls without a conversation' do
    [{ status: 'completed' }, { direction: 'outbound' }, { conversation: nil }].each do |attrs|
      other = create(:twilio_voice_call, inbox: inbox, conversation: conversation, status: 'missed')
      other.update!(attrs)
      described_class.perform_now(other.id)
    end

    expect(member.notifications.count).to eq(0)
  end

  it 'is asked for by the notifier only when the call ended without an answer' do
    ringing = create(:twilio_voice_call, inbox: inbox, conversation: conversation)
    expect { TwilioVoice::Notifier.new(ringing).updated! }.not_to have_enqueued_job(described_class)

    ringing.finish!(status: 'missed')
    expect { TwilioVoice::Notifier.new(ringing).updated! }.to have_enqueued_job(described_class).with(ringing.id)
  end
end

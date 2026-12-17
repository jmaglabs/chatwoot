require 'rails_helper'

RSpec.describe ConversationVideoCalls::ExpireJob do
  let(:call) { create(:conversation_video_call) }

  it 'closes a room whose deadline passed and logs it' do
    call.update!(expires_at: 1.minute.ago)

    described_class.perform_now(call.id)

    expect(call.reload).to have_attributes(status: 'ended', end_reason: 'expired', ended_by: nil)
    expect(call.conversation.messages.activity.last.content)
      .to eq('Video call closed automatically · the contact did not join')
  end

  it 'schedules itself again when the deadline moved forward' do
    expect { described_class.perform_now(call.id) }.to have_enqueued_job(described_class).with(call.id)
    expect(call.reload).to be_live
  end
end

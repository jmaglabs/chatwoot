require 'rails_helper'

RSpec.describe VideoCallChannel do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:call) { create(:conversation_video_call, conversation: conversation, created_by: agent) }
  let(:stream) { "conversation_video_call_#{call.id}" }

  before do
    create(:inbox_member, inbox: conversation.inbox, user: agent)
    stub_connection
  end

  describe 'contact (public link)' do
    it 'joins with the token and marks the first join' do
      expect { subscribe(token: call.token) }.to have_broadcasted_to(stream).with(from: 'server', kind: 'guest_joined')

      expect(subscription).to be_confirmed
      expect(subscription).to have_stream_from(stream)
      expect(call.reload.guest_joined_at).to be_present
      expect(call.expires_at).to be > 3.hours.from_now
    end

    it 'is rejected with a wrong, expired or ended token' do
      subscribe(token: 'a' * 64)
      expect(subscription).to be_rejected

      call.update!(expires_at: 1.minute.ago)
      subscribe(token: call.token)
      expect(subscription).to be_rejected

      call.update!(expires_at: 10.minutes.from_now, status: :ended)
      subscribe(token: call.token)
      expect(subscription).to be_rejected
    end

    it 'relays signals with the sender role' do
      subscribe(token: call.token)

      expect { perform :signal, kind: 'answer', payload: { 'sdp' => 'v=0' } }
        .to have_broadcasted_to(stream).with(from: 'guest', kind: 'answer', payload: { 'sdp' => 'v=0' })
    end

    it 'ignores unknown kinds, oversized payloads and signals after the room ended' do
      subscribe(token: call.token)

      expect { perform :signal, kind: 'shell', payload: {} }.not_to have_broadcasted_to(stream)
      expect { perform :signal, kind: 'ice', payload: { 'x' => 'a' * 20_000 } }.not_to have_broadcasted_to(stream)
      call.update!(status: :ended)
      expect { perform :signal, kind: 'ice', payload: {} }.not_to have_broadcasted_to(stream)
    end

    it 'says bye when the contact leaves' do
      subscribe(token: call.token)

      expect { unsubscribe }.to have_broadcasted_to(stream).with(from: 'guest', kind: 'bye', payload: nil)
    end
  end

  describe 'agent' do
    it 'joins with the pubsub token when the agent can see the conversation' do
      subscribe(call_id: call.id, user_id: agent.id, pubsub_token: agent.pubsub_token)

      expect(subscription).to be_confirmed
      expect(subscription).to have_stream_from(stream)
      expect(call.reload.guest_joined_at).to be_nil
    end

    it 'is rejected for agents outside the inbox, other accounts or a wrong pubsub token' do
      outsider = create(:user, account: account, role: :agent)
      subscribe(call_id: call.id, user_id: outsider.id, pubsub_token: outsider.pubsub_token)
      expect(subscription).to be_rejected

      stranger = create(:user, role: :administrator)
      subscribe(call_id: call.id, user_id: stranger.id, pubsub_token: stranger.pubsub_token)
      expect(subscription).to be_rejected

      subscribe(call_id: call.id, user_id: agent.id, pubsub_token: 'wrong')
      expect(subscription).to be_rejected
    end
  end
end

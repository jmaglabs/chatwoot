require 'rails_helper'

RSpec.describe NumberedCall do
  include_context 'with Twilio voice encryption'

  def whatsapp_call(conversation)
    WhatsappVoiceCall.create!(account: conversation.account, inbox: conversation.inbox, conversation: conversation,
                              provider_call_id: "wacid.#{SecureRandom.hex(8)}")
  end

  it 'counts WhatsApp, phone and video calls of the account together', :aggregate_failures do
    conversation = create(:conversation)
    phone = create(:twilio_voice_call, account: conversation.account)
    calls = [whatsapp_call(conversation), phone, create(:conversation_video_call, conversation: conversation), whatsapp_call(conversation)]

    expect(calls.sort_by(&:created_at).map(&:display_id)).to eq([1, 2, 3, 4])
    expect(calls).to all(have_attributes(changed?: false))
    expect(calls.map { |call| call.class.find(call.id).display_id }).to eq(calls.map(&:display_id))
  end

  it 'starts again in another account, and deletes the sequence with the account', :aggregate_failures do
    first, second = create_list(:conversation, 2)
    2.times { whatsapp_call(first) }

    expect(whatsapp_call(second).display_id).to eq(1)

    sequences = "SELECT COUNT(*) FROM pg_sequences WHERE sequencename = 'call_dpid_seq_#{second.account_id}'"
    expect { second.account.destroy! }.to change { Account.connection.select_value(sequences) }.from(1).to(0)
  end

  describe 'with calls at the same time' do
    # Each thread needs its own committed transaction, as two webhooks have.
    self.use_transactional_tests = false

    let(:conversation) { create(:conversation) }

    after do
      account = conversation.account
      perform_enqueued_jobs(only: ActiveRecord::DestroyAssociationAsyncJob) do
        account.conversations.destroy_all
        account.contacts.destroy_all
        account.inboxes.destroy_all
        account.destroy!
      end
    end

    it 'never gives the same number twice' do
      account_id, inbox_id, id = conversation.values_at(:account_id, :inbox_id, :id)
      ready = Queue.new
      go = Queue.new
      threads = Array.new(4) do |index|
        Thread.new do
          ActiveRecord::Base.connection_pool.with_connection do
            ready << index
            go.pop
            Array.new(5) do |turn|
              next ConversationVideoCall.create!(account_id: account_id, conversation_id: id, expires_at: 1.hour.from_now) if index.odd?

              WhatsappVoiceCall.create!(account_id: account_id, inbox_id: inbox_id, conversation_id: id, provider_call_id: "wacid.#{index}.#{turn}")
            end.map(&:display_id)
          end
        end
      end
      4.times { ready.pop }
      4.times { go << true }

      expect(threads.flat_map(&:value)).to match_array(1..20)
    end
  end
end

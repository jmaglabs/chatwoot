# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Notification do
  include ActiveJob::TestHelper

  context 'with associations' do
    it { is_expected.to belong_to(:account) }
    it { is_expected.to belong_to(:user) }
  end

  context 'with default order by' do
    it 'sort by primary id desc' do
      notification1 = create(:notification)
      create(:notification)
      notification3 = create(:notification)

      expect(described_class.all.first.id).to eq notification1.id
      expect(described_class.all.last.id).to eq notification3.id
    end
  end

  context 'when push_title is called' do
    it 'returns appropriate title suited for the notification type conversation_creation' do
      notification = create(:notification, notification_type: 'conversation_creation')
      expect(notification.push_message_title).to eq "A conversation (##{notification.primary_actor.display_id}) \
has been created in #{notification.primary_actor.inbox.name}"
    end

    it 'returns appropriate title suited for the notification type conversation_assignment' do
      notification = create(:notification, notification_type: 'conversation_assignment')
      expect(notification.push_message_title).to eq "A conversation (##{notification.primary_actor.display_id}) \
has been assigned to you"
    end

    it 'returns appropriate title suited for the notification type assigned_conversation_new_message' do
      message = create(:message, sender: create(:user), content: Faker::Lorem.paragraphs(number: 2))
      notification = create(:notification, notification_type: 'assigned_conversation_new_message', primary_actor: message.conversation,
                                           secondary_actor: message)

      expect(notification.push_message_title).to eq "A new message is created in conversation (##{notification.primary_actor.display_id})"
    end

    it 'returns appropriate title suited for the notification type assigned_conversation_new_message when attachment message' do
      # checking content nil should be suffice for attachments
      message = create(:message, sender: create(:user), content: nil)
      notification = create(:notification, notification_type: 'assigned_conversation_new_message', primary_actor: message.conversation,
                                           secondary_actor: message)

      expect(notification.push_message_title).to eq "A new message is created in conversation (##{notification.primary_actor.display_id})"
    end

    it 'returns appropriate title suited for the notification type participating_conversation_new_message' do
      message = create(:message, sender: create(:user), content: Faker::Lorem.paragraphs(number: 2))
      notification = create(:notification, notification_type: 'participating_conversation_new_message', primary_actor: message.conversation,
                                           secondary_actor: message)

      expect(notification.push_message_title).to eq "A new message is created in conversation (##{notification.primary_actor.display_id})"
    end

    it 'returns appropriate title suited for the notification type conversation_mention' do
      message = create(:message, sender: create(:user), content: 'Hey [@John](mention://user/1/john), can you check this ticket?')
      notification = create(:notification, notification_type: 'conversation_mention', primary_actor: message.conversation,
                                           secondary_actor: message)

      expect(notification.push_message_title).to eq "You have been mentioned in conversation (##{notification.primary_actor.display_id})"
    end
  end

  context 'when push_message_body is called' do
    it 'returns appropriate body suited for the notification type conversation_creation' do
      conversation = create(:conversation)
      message = create(:message, sender: create(:user), content: Faker::Lorem.paragraphs(number: 2), conversation: conversation)
      notification = create(:notification, notification_type: 'conversation_creation', primary_actor: conversation, secondary_actor: message)
      expect(notification.push_message_body).to eq "#{message.sender.name}: #{message.content.truncate_words(10)}"
    end

    it 'returns appropriate body suited for the notification type conversation_assignment' do
      conversation = create(:conversation)
      message = create(:message, sender: create(:user), content: Faker::Lorem.paragraphs(number: 2), conversation: conversation)
      notification = create(:notification, notification_type: 'conversation_assignment', primary_actor: conversation, secondary_actor: message)
      expect(notification.push_message_body).to eq "#{message.sender.name}: #{message.content.truncate_words(10)}"
    end

    it 'returns appropriate body suited for the notification type conversation_assignment with outgoing message only' do
      conversation = create(:conversation)
      message = create(:message, sender: create(:user), content: Faker::Lorem.paragraphs(number: 2), message_type: :outgoing,
                                 conversation: conversation)
      notification = create(:notification, notification_type: 'conversation_assignment', primary_actor: conversation, secondary_actor: message)
      expect(notification.push_message_body).to eq "#{message.sender.name}: #{message.content.truncate_words(10)}"
    end

    it 'returns appropriate body suited for the notification type assigned_conversation_new_message' do
      conversation = create(:conversation)
      message = create(:message, sender: create(:user), content: Faker::Lorem.paragraphs(number: 2), conversation: conversation)
      notification = create(:notification, notification_type: 'assigned_conversation_new_message', primary_actor: conversation,
                                           secondary_actor: message)
      expect(notification.push_message_body).to eq "#{message.sender.name}: #{message.content.truncate_words(10)}"
    end

    it 'returns appropriate body suited for the notification type assigned_conversation_new_message when attachment message' do
      conversation = create(:conversation)
      message = create(:message, sender: create(:user), content: nil, conversation: conversation)
      attachment = message.attachments.new(file_type: :image, account_id: message.account_id)
      attachment.file.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')
      message.save!
      notification = create(:notification, notification_type: 'assigned_conversation_new_message', primary_actor: conversation,
                                           secondary_actor: message)
      expect(notification.push_message_body).to eq "#{message.sender.name}: Attachment"
    end

    it 'returns appropriate body suited for the notification type participating_conversation_new_message having multple mention' do
      conversation = create(:conversation)
      message = create(:message, sender: create(:user),
                                 content: 'Hey [@John](mention://user/1/john), [@Alisha Peter](mention://user/2/alisha) can you check this ticket?',
                                 conversation: conversation)
      notification = create(:notification, notification_type: 'participating_conversation_new_message', primary_actor: conversation,
                                           secondary_actor: message)
      expect(notification.push_message_body).to eq "#{message.sender.name}: Hey @John, @Alisha Peter can you check this ticket?"
    end

    it 'returns appropriate body suited for the notification type conversation_mention if username contains white space' do
      conversation = create(:conversation)
      message = create(:message, sender: create(:user), content: 'Hey [@John Peter](mention://user/1/john%20K) please check this?',
                                 conversation: conversation)
      notification = create(:notification, notification_type: 'conversation_mention', primary_actor: conversation, secondary_actor: message)
      expect(notification.push_message_body).to eq "#{message.sender.name}: Hey @John Peter please check this?"
    end

    it 'returns appropriate body suited for the notification type conversation_mention if username contains emoji' do
      conversation = create(:conversation)
      content = 'Hey [@👍 customer support](mention://team/1/%F0%9F%91%8D%20customer%20support) please check this?'
      message = create(:message, sender: create(:user), content: content, conversation: conversation)
      notification = create(:notification, notification_type: 'conversation_mention', primary_actor: conversation, secondary_actor: message)
      expect(notification.push_message_body).to eq "#{message.sender.name}: Hey @👍 customer support please check this?"
    end

    it 'returns appropriate body suited for the notification type conversation_mention if team name contains emoji and spaces' do
      conversation = create(:conversation)
      content = 'Please check [@🚀 Development Team](mention://team/2/%F0%9F%9A%80%20Development%20Team)'
      message = create(:message, sender: create(:user), content: content, conversation: conversation)
      notification = create(:notification, notification_type: 'conversation_mention', primary_actor: conversation, secondary_actor: message)
      expect(notification.push_message_body).to eq "#{message.sender.name}: Please check @🚀 Development Team"
    end

    it 'returns appropriate body suited for the notification type conversation_mention with mixed emoji and regular mentions' do
      conversation = create(:conversation)
      content = 'Hey [@John Doe](mention://user/1/John%20Doe) and ' \
                '[@👍 customer support](mention://team/1/%F0%9F%91%8D%20customer%20support) please review'
      message = create(:message, sender: create(:user), content: content, conversation: conversation)
      notification = create(:notification, notification_type: 'conversation_mention', primary_actor: conversation, secondary_actor: message)
      expect(notification.push_message_body).to eq "#{message.sender.name}: Hey @John Doe and @👍 customer support please review"
    end

    it 'returns appropriate body suited for the notification type conversation_mention with special characters in names' do
      conversation = create(:conversation)
      content = 'Please review [@user@domain.com](mention://user/4/user%40domain.com)'
      message = create(:message, sender: create(:user), content: content, conversation: conversation)
      notification = create(:notification, notification_type: 'conversation_mention', primary_actor: conversation, secondary_actor: message)
      expect(notification.push_message_body).to eq "#{message.sender.name}: Please review @user@domain.com"
    end

    it 'calls remove duplicate notification job' do
      allow(Notification::RemoveDuplicateNotificationJob).to receive(:perform_later)
      notification = create(:notification, notification_type: 'conversation_mention')
      expect(Notification::RemoveDuplicateNotificationJob).to have_received(:perform_later).with(notification)
    end
  end

  context 'when fcm push data' do
    it 'returns correct data for primary actor conversation' do
      notification = create(:notification, notification_type: 'conversation_creation')
      expect(notification.fcm_push_data[:primary_actor]).to eq({
                                                                 'id' => notification.primary_actor.display_id
                                                               })
    end

    it 'returns correct data for primary actor message' do
      message = create(:message, sender: create(:user), content: Faker::Lorem.paragraphs(number: 2))
      notification = create(:notification, notification_type: 'assigned_conversation_new_message', primary_actor: message.conversation,
                                           secondary_actor: message)
      expect(notification.fcm_push_data[:primary_actor]).to eq({
                                                                 'id' => notification.primary_actor.display_id
                                                               })
    end

    it 'includes the account id so the mobile app can open the conversation in the right account' do
      notification = create(:notification, notification_type: 'conversation_creation')
      expect(notification.fcm_push_data[:account_id]).to eq(notification.account_id)
    end
  end

  context 'when push event data is built' do
    it 'flags a conversation that the AI passed to a person' do
      notification = create(:notification, notification_type: 'conversation_assignment')
      expect(notification.push_event_data[:ai_handoff]).to be(false)

      CrmAiHandoff.create!(account: notification.account, conversation: notification.primary_actor, reason: 'customer_asked')
      expect(notification.push_event_data[:ai_handoff]).to be(true)
    end
  end

  context 'when notification type is conversation_reminder' do
    let(:conversation) { create(:conversation) }
    let(:creator) { create(:user, account: conversation.account, role: :administrator) }
    let(:target) { create(:user, account: conversation.account, role: :administrator) }
    let(:reminder) do
      create(:conversation_reminder, conversation: conversation, target_user: target, created_by: creator, note: note)
    end
    let(:notification) do
      create(:notification, notification_type: 'conversation_reminder', primary_actor: conversation,
                            secondary_actor: reminder, user: target, account: conversation.account)
    end

    context 'with a note and a different creator' do
      let(:note) { 'Ligar para confirmar o orçamento' }

      it 'uses the reminder title' do
        expect(notification.push_message_title).to eq("Reminder for conversation ##{conversation.display_id}")
      end

      it 'prefixes the body with the creator name' do
        expect(notification.push_message_body).to eq("#{creator.name}: #{note}")
      end
    end

    context 'when the target created the reminder' do
      let(:creator) { target }
      let(:note) { 'Retornar contato' }

      it 'does not prefix the body with the creator name' do
        expect(notification.push_message_body).to eq(note)
      end
    end

    context 'without a note' do
      let(:note) { '' }

      it 'uses the fallback body' do
        expect(notification.push_message_body).to eq('Pick up this conversation again')
      end
    end
  end

  context 'when primary actor is deleted' do
    let!(:conversation) { create(:conversation) }

    it 'clears notifications' do
      notification = create(:notification, notification_type: 'conversation_creation', primary_actor: conversation)
      perform_enqueued_jobs do
        conversation.inbox.destroy!
      end

      expect { notification.reload }.to raise_error(ActiveRecord::RecordNotFound)
    end
  end

  context 'when notification type is a missed call' do
    include_context 'with Twilio voice encryption'

    let(:account) { create(:account) }
    let(:user) { create(:user, account: account, role: :administrator) }
    let(:contact) { create(:contact, account: account, name: 'Ana') }
    let(:conversation) { create(:conversation, account: account, contact: contact, inbox: create(:channel_twilio_voice, account: account).inbox) }
    let(:call) do
      create(:twilio_voice_call, inbox: conversation.inbox, conversation: conversation, contact: contact, status: 'missed')
    end
    let(:notification) do
      create(:notification, notification_type: 'voice_call_missed', primary_actor: conversation, secondary_actor: call,
                            user: user, account: account)
    end

    it 'names the inbox and who called, and carries the number of the call' do
      expect(notification.push_message_title).to eq("Missed call · #{conversation.inbox.name}")
      expect(notification.push_message_body).to eq("Ana: Missed call from #{call.from_number}")
      expect(notification.push_event_data[:secondary_actor]).to include(display_id: call.display_id, status: 'missed')
    end

    it 'tells when the AI took a message' do
      call.update!(details: { 'ai' => { 'mode' => 'message', 'message_taken' => true, 'agent_name' => 'Sofia' } })

      expect(notification.push_message_body).to eq('Ana: Missed call · message taken by the AI (Sofia)')
    end
  end

  context 'when notification type is a support case' do
    let(:conversation) { create(:conversation) }
    let(:user) { create(:user, account: conversation.account, role: :administrator) }
    let(:support_case) { SupportCase.create!(conversation: conversation, title: 'Confirmar o prazo de entrega', details: 'Prazo') }

    it 'shows the conversation in the title and the case in the body' do
      notification = create(:notification, notification_type: 'support_case_opened', primary_actor: conversation,
                                           secondary_actor: support_case, user: user, account: conversation.account)

      expect(notification.push_message_title).to eq("New case in conversation ##{conversation.display_id}")
      expect(notification.push_message_body).to eq('Confirmar o prazo de entrega')
      expect(notification.push_event_data[:secondary_actor]).to include(title: 'Confirmar o prazo de entrega')
    end

    it 'rings a member whose setting was missing, with the defaults' do
      user.notification_settings.where(account_id: conversation.account_id).destroy_all

      expect do
        create(:notification, notification_type: 'support_case_opened', primary_actor: conversation,
                              secondary_actor: support_case, user: user, account: conversation.account)
      end.to have_enqueued_job(Notification::PushNotificationJob).and have_enqueued_job(Notification::EmailNotificationJob)
      expect(user.notification_settings.find_by(account_id: conversation.account_id)).to be_present
    end

    it 'has its own title when the case waits' do
      notification = create(:notification, notification_type: 'support_case_stale', primary_actor: conversation,
                                           secondary_actor: support_case, user: user, account: conversation.account)

      expect(notification.push_message_title).to eq("Case without news in conversation ##{conversation.display_id}")
    end
  end
end

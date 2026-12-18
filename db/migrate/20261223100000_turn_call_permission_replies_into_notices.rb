# The customer's answer to a WhatsApp call permission request used to be saved as an incoming
# message. New answers are system notices (Whatsapp::VoiceCalls::PermissionReply); this turns the
# saved ones into the same notice, so they stop counting as something the customer wrote.
#
# Only an incoming message of a WhatsApp Cloud inbox whose whole text is one of the fixed texts the
# app wrote is touched. The date, the source_id (which stops repeated webhooks) and the request
# stay as they are. Safe to run again.
class TurnCallPermissionRepliesIntoNotices < ActiveRecord::Migration[7.2]
  # The texts exist since December 2026.
  FIRST_DAY = '2026-12-01'.freeze
  ATTRIBUTE = 'whatsapp_call_permission'.freeze

  TEXTS = {
    %r{\A✅ Permitiu ligações da empresa até (?<until>\d{2}/\d{2} \d{2}:\d{2}|-)\z} => '%<name>s permitiu ligações da empresa até %<until>s',
    /\A✅ Permitiu ligações da empresa \(sem prazo\)\z/ => '%<name>s permitiu ligações da empresa (sem prazo)',
    /\A❌ Recusou ligações da empresa\z/ => '%<name>s recusou ligações da empresa',
    %r{\A✅ Allowed calls from the business until (?<until>\d{2}/\d{2} \d{2}:\d{2}|-)\z} => '%<name>s allowed calls from the business until %<until>s',
    /\A✅ Allowed calls from the business \(no expiry\)\z/ => '%<name>s allowed calls from the business (no expiry)',
    /\A❌ Declined calls from the business\z/ => '%<name>s declined calls from the business'
  }.freeze
  PREFIXES = ['✅ Permitiu ligações da empresa%', '❌ Recusou ligações da empresa%',
              '✅ Allowed calls from the business%', '❌ Declined calls from the business%'].freeze

  def up
    saved_replies.find_each { |message| turn_into_notice(message) }
  end

  def down
    # Keep the notices: the previous version shows them too.
  end

  private

  def saved_replies
    cloud_inboxes = Inbox.where(channel_type: 'Channel::Whatsapp', channel_id: Channel::Whatsapp.where(provider: 'whatsapp_cloud').select(:id))
                         .select(:id)
    Message.incoming.where(sender_type: 'Contact', inbox_id: cloud_inboxes, created_at: FIRST_DAY..)
           .where('content LIKE ANY (ARRAY[?])', PREFIXES)
  end

  def turn_into_notice(message)
    pattern, text = TEXTS.find { |regexp, _| regexp.match?(message.content) }
    return if pattern.blank?

    contact = Contact.find_by(id: message.sender_id)
    name = contact&.name.presence || contact&.phone_number.presence
    return if name.blank?

    content = format(text, name: name, until: pattern.match(message.content).named_captures['until'])
    message.update_columns( # rubocop:disable Rails/SkipsModelValidations
      message_type: :activity, content: content, processed_message_content: content, sender_type: nil, sender_id: nil,
      content_attributes: { ATTRIBUTE => { 'type' => 'reply' } }
    )
    stop_waiting(message)
  end

  # A saved answer could be what made the conversation wait for the team, since the answer or since the
  # conversation it opened. If the customer wrote nothing before it, the conversation waits since the
  # next customer message, or stops waiting. Other waits, such as a bot handoff, stay.
  def stop_waiting(message)
    conversation = message.conversation
    waiting_since = conversation&.waiting_since
    return if waiting_since.blank?
    return unless [conversation.created_at, message.created_at].include?(waiting_since)

    written = conversation.messages.incoming
    return if written.exists?(created_at: waiting_since...message.created_at)

    conversation.update_columns(waiting_since: written.where(created_at: message.created_at..).minimum(:created_at)) # rubocop:disable Rails/SkipsModelValidations
  end
end

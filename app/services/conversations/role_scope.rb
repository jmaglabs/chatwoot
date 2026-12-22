# Which conversations the role of a person lets them open, on top of the inbox rules:
#   conversation_manage                every conversation of their inboxes (also the fixed Agent)
#   conversation_unassigned_manage     the ones without a person, plus their own
#   conversation_participating_manage  only their own: assigned to them, answered by them next to the
#                                      assignee ("Também atendem") or where they take part
# Email conversations also need webmail_view: they live in the Webmail (Conversations::ChannelRule).
class Conversations::RoleScope
  ALL = 'conversation_manage'.freeze
  UNASSIGNED = 'conversation_unassigned_manage'.freeze
  WEBMAIL = 'webmail_view'.freeze

  def initialize(account_user)
    @account_user = account_user
  end

  def self.for(account, user)
    new(account.account_users.find_by(user_id: user.id))
  end

  # Only some conversations of the inboxes, by who has them.
  def restricted?
    account_user.present? && !account_user.allowed?(ALL)
  end

  def apply(conversations)
    conversations = without_email(conversations) unless webmail?
    return conversations unless restricted?

    table = Conversation.arel_table
    visible = table[:assignee_id].eq(account_user.user_id).or(table[:id].in(taking_part.arel)).or(table[:id].in(answering.arel))
    visible = visible.or(table[:assignee_id].eq(nil)) if unassigned?
    conversations.where(visible)
  end

  def allows?(conversation)
    return false if !webmail? && Conversations::ChannelRule.email_conversation?(conversation)
    return true if !restricted? || conversation.assignee_id == account_user.user_id
    return true if unassigned? && conversation.assignee_id.nil?

    own?(conversation)
  end

  # Calls (WhatsappVoiceCall, TwilioVoiceCall) of the conversations they open, plus the ones they are in
  # and the ones not tied to a conversation.
  def apply_to_calls(calls)
    return calls unless restricted?

    opened = apply(Conversation.where(account_id: account_user.account_id)).select(:id)
    visible = calls.where(conversation_id: nil).or(calls.where(conversation_id: opened)).or(calls.where(agent_id: account_user.user_id))
    return visible unless calls.klass.respond_to?(:transferring_to)

    visible.or(calls.merge(TwilioVoiceCall.transferring_to(account_user.user_id)))
  end

  # The person started or answered something in this conversation, so it is also theirs.
  def join!(conversation)
    return if conversation.nil? || !restricted? || conversation.assignee_id == account_user.user_id

    conversation.conversation_participants.find_or_create_by!(user_id: account_user.user_id)
  end

  private

  attr_reader :account_user

  def person
    { account_id: account_user.account_id, user_id: account_user.user_id }
  end

  # The conversations the person takes part in.
  def taking_part
    ConversationParticipant.where(person).select(:conversation_id)
  end

  # The conversations the person also answers next to the assignee ("Também atendem").
  def answering
    ConversationCoAssignee.where(person).select(:conversation_id)
  end

  def own?(conversation)
    taking_part.exists?(conversation_id: conversation.id) || answering.exists?(conversation_id: conversation.id)
  end

  # Only the emails: the conversation of a call follows the rules of its inbox.
  def without_email(conversations)
    conversations.where.not(inbox_id: Conversations::ChannelRule.email_inbox_ids(account_user.account))
  end

  def webmail?
    account_user.nil? || account_user.allowed?(WEBMAIL)
  end

  def unassigned?
    account_user.allowed?(UNASSIGNED)
  end
end

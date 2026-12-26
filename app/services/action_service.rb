class ActionService
  include EmailHelper

  # Actions that reach the customer: who is in the blacklist gets none of them and the team is told.
  CUSTOMER_ACTIONS = %w[send_message send_attachment send_whatsapp_template].freeze

  def initialize(conversation)
    @conversation = conversation.reload
    @account = @conversation.account
  end

  def mute_conversation(_params)
    @conversation.mute!
  end

  def snooze_conversation(_params)
    return if refused_by_pending_rule?('snoozed')

    @conversation.snoozed!
  end

  def resolve_conversation(_params)
    @conversation.resolved!
  end

  def open_conversation(_params)
    @conversation.take_on_opening
    @conversation.open!
  end

  def pending_conversation(_params)
    return if refused_by_pending_rule?('pending')

    @conversation.pending!
  end

  def change_status(status)
    return if refused_by_pending_rule?(status[0])

    @conversation.take_on_opening if status[0] == 'open'
    @conversation.update!(status: status[0])
  end

  def change_priority(priority)
    @conversation.update!(priority: (priority[0] == 'nil' ? nil : priority[0]))
  end

  def add_label(labels)
    return if labels.empty?

    @conversation.reload.add_labels(labels)
  end

  def assign_agent(agent_ids = [])
    return @conversation.with_lock { @conversation.update!(assignee_id: nil) } if agent_ids[0] == 'nil'

    agent_ids = [last_responding_agent_id] if agent_ids[0] == 'last_responding_agent'
    return unless agent_belongs_to_inbox?(agent_ids)

    @agent = @account.users.find_by(id: agent_ids)
    return unless @agent.present? && @agent.confirmed?

    Conversations::AssignmentService.new(conversation: @conversation, assignee_id: @agent.id).perform
  end

  def remove_label(labels)
    return if labels.empty?

    labels = @conversation.label_list - labels
    @conversation.update(label_list: labels)
  end

  def assign_team(team_ids = [])
    # Keep nil/0 handling for existing automation and macro payloads.
    should_unassign = team_ids.blank? || %w[nil 0].include?(team_ids[0].to_s)
    return @conversation.with_lock { @conversation.update!(team_id: nil) } if should_unassign

    # check if team belongs to account only if team_id is present
    # if team_id is nil, then it means that the team is being unassigned
    return unless !team_ids[0].nil? && team_belongs_to_account?(team_ids)

    @conversation.with_lock { @conversation.update!(team_id: team_ids[0]) }
  end

  def remove_assigned_agent(_params)
    @conversation.with_lock { @conversation.update!(assignee_id: nil) }
  end

  def remove_assigned_team(_params)
    @conversation.with_lock { @conversation.update!(team_id: nil) }
  end

  def send_email_transcript(emails)
    return unless @account.email_transcript_enabled?

    emails = emails[0].gsub(/\s+/, '').split(',').map { |email| parse_email_variables(@conversation, email) }
    blocked_emails = ContactBlacklist.blocked_emails(@account, emails.compact_blank)
    ContactBlacklist.notify_skipped!(@conversation, :transcript) if blocked_emails.any?

    (emails - blocked_emails).each do |email|
      break unless @account.within_email_rate_limit?

      ConversationReplyMailer.with(account: @conversation.account).conversation_transcript(@conversation, email)&.deliver_later
      @account.increment_email_sent_count
    end
  end

  private

  # What Conversations::PendingRule never allows is skipped, so the other actions go on.
  def refused_by_pending_rule?(status)
    return false unless Conversations::PendingRule.applies_to?(@conversation)

    (status == 'pending' && !@conversation.pending?) || (status == 'snoozed' && @conversation.pending?)
  end

  # kind: who runs the actions, :automation or :macro (ContactBlacklist::NOTICES).
  def stopped_by_blacklist?(action_name, kind)
    return false unless CUSTOMER_ACTIONS.include?(action_name.to_s) && ContactBlacklist.blocked?(@conversation.contact)

    ContactBlacklist.notify_skipped!(@conversation, kind) unless @blacklist_notified
    @blacklist_notified = true
  end

  def last_responding_agent_id
    @conversation.messages.outgoing.where(sender_type: 'User', private: false).last&.sender_id
  end

  def agent_belongs_to_inbox?(agent_ids)
    member_ids = @conversation.inbox.members.pluck(:user_id)
    assignable_agent_ids = member_ids + @account.administrators.ids

    assignable_agent_ids.include?(agent_ids[0])
  end

  def team_belongs_to_account?(team_ids)
    @account.team_ids.include?(team_ids[0])
  end

  def conversation_a_tweet?
    return false if @conversation.additional_attributes.blank?

    @conversation.additional_attributes['type'] == 'tweet'
  end
end

# Open conversations of the flow's account (and inboxes, when chosen) where the
# last public message is ours and is older than the flow's silence hours.
#
# Only conversations whose silence time ended after the flow was turned on
# count (last message + silence hours >= activated_at): turning a flow on never
# sweeps the conversations that were already quiet before.
#
# A conversation is skipped while the flow runs on it and also when the flow
# already ran there after the customer's last message: the customer has to
# write again before the same flow can start again, so a flow never chases its
# own messages in a loop.
class Crm::Followups::SilenceFinder
  def initialize(flow, now: Time.current)
    @flow = flow
    @now = now
  end

  def conversation_ids(limit:)
    hours = @flow.config_id('silence_hours')
    return [] if hours.nil? || limit <= 0 || @flow.activated_at.nil?

    scope = Conversation.where(account_id: @flow.account_id, status: Conversation.statuses[:open])
    scope = scope.where(inbox_id: @flow.inbox_ids) if @flow.inbox_ids.any?
    scope.joins(last_message_join)
         .where(last_message: { message_type: Message.message_types[:outgoing], created_at: silence_window(hours) })
         .where.not(run_exists_sql)
         .order('last_message.created_at ASC, conversations.id ASC')
         .limit(limit)
         .pluck(:id)
  end

  private

  # Our last message must be old enough, but its silence time must end after
  # the flow was turned on.
  def silence_window(hours)
    (@flow.activated_at - hours.hours)..(@now - hours.hours)
  end

  def public_types
    [Message.message_types[:incoming], Message.message_types[:outgoing]]
  end

  def last_message_join
    ActiveRecord::Base.sanitize_sql_array([<<~SQL.squish, public_types])
      CROSS JOIN LATERAL (
        SELECT messages.message_type, messages.created_at FROM messages
        WHERE messages.conversation_id = conversations.id AND messages.account_id = conversations.account_id
          AND messages.private = FALSE AND messages.message_type IN (?)
        ORDER BY messages.created_at DESC, messages.id DESC LIMIT 1
      ) last_message
    SQL
  end

  def run_exists_sql
    active_statuses = CrmFollowupRun.statuses.values_at(*CrmFollowupRun::ACTIVE_STATUSES)
    ActiveRecord::Base.sanitize_sql_array([<<~SQL.squish, @flow.id, active_statuses, Message.message_types[:incoming]])
      EXISTS (
        SELECT 1 FROM crm_followup_runs
        WHERE crm_followup_runs.flow_id = ? AND crm_followup_runs.conversation_id = conversations.id
          AND (crm_followup_runs.status IN (?) OR crm_followup_runs.created_at > COALESCE((
            SELECT MAX(incoming.created_at) FROM messages incoming
            WHERE incoming.conversation_id = conversations.id AND incoming.account_id = conversations.account_id
              AND incoming.private = FALSE AND incoming.message_type = ?
          ), '-infinity'::timestamp))
      )
    SQL
  end
end

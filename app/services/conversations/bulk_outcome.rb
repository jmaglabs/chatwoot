# What a bulk action changes and what the rules refuse, told to the screen when
# the person applies it: BulkActionsJob runs later and skips the refused ones.
class Conversations::BulkOutcome
  pattr_initialize [:account!, :user!, :params!]

  # { updated: 3, refused: { take_before_snooze: 2 } }
  def perform
    refused = conversations.filter_map { |conversation| refusal(conversation) }.tally
    updated = conversations.size - refused.values.sum
    out_of_reach = ids.size - conversations.size
    refused[:no_access] = out_of_reach if out_of_reach.positive?

    { updated: updated, refused: refused }
  end

  private

  def refusal(conversation)
    return :assigned_to_other if refused_fields(conversation).any?
    return :not_assignable if unreachable_assignee?(conversation)

    Conversations::PendingRule.status_refusal(conversation, fields[:status]) if fields[:status].present?
  end

  def refused_fields(conversation)
    Conversations::ReplyRule.new(conversation: conversation, user: user).refused_fields(fields)
  end

  def unreachable_assignee?(conversation)
    fields[:assignee_id].present? && !conversation.inbox.assignable_agent?(fields[:assignee_id])
  end

  def conversations
    @conversations ||= Conversations::PermissionFilterService.new(
      account.conversations.where(display_id: ids), user, account
    ).perform.includes(:account, :inbox).to_a
  end

  def ids
    @ids ||= Array(params[:ids]).map(&:to_i).uniq
  end

  def fields
    params[:fields] || {}
  end
end

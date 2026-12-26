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
    return :assigned_to_other if fields.key?(:assignee_id) && !can_change_assignee?(conversation)

    Conversations::PendingRule.status_refusal(conversation, fields[:status]) if fields[:status].present?
  end

  def can_change_assignee?(conversation)
    Conversations::ReplyRule.new(conversation: conversation, user: user).can_change_assignee?(nil)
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

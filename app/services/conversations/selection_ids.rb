# "Selecionar todas": the ids of every conversation of a list (tab, inbox, label, team,
# folder or filter), not only the pages the dashboard loaded. The scope comes from the
# list itself, so it already keeps only the conversations the person may see.
class Conversations::SelectionIds
  LIMIT = 10_000

  def initialize(scope)
    @scope = scope
  end

  def perform
    rows = ids_scope.order(last_activity_at: :desc, id: :desc).limit(LIMIT).pluck(:display_id, :inbox_id)
    count = rows.size < LIMIT ? rows.size : ids_scope.count

    {
      ids: rows.map(&:first),
      inbox_ids: rows.map(&:last).uniq,
      count: count,
      truncated: count > rows.size,
      limit: LIMIT
    }
  end

  private

  # A subquery keeps the joins and tag conditions of the list without repeating rows.
  def ids_scope
    @ids_scope ||= Conversation.where(
      id: @scope.except(:includes, :preload, :eager_load, :order, :select, :limit, :offset).select('conversations.id')
    )
  end
end

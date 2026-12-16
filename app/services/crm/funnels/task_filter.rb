# Board filters: q (title, contact name or email), assignee_id (id or "none"),
# priority (low/medium/high/urgent or "none") and mine=true.
class Crm::Funnels::TaskFilter
  def initialize(scope:, params:, user:)
    @scope = scope
    @params = params
    @user = user
  end

  def perform
    scope = filter_by_assignee(@scope)
    scope = filter_by_priority(scope)
    scope = scope.where(assignee_id: @user.id) if ActiveModel::Type::Boolean.new.cast(@params[:mine])
    filter_by_query(scope)
  end

  private

  def filter_by_assignee(scope)
    value = @params[:assignee_id].to_s
    return scope.where(assignee_id: nil) if value == 'none'
    return scope.where(assignee_id: value.to_i) if value.match?(/\A\d+\z/)

    scope
  end

  def filter_by_priority(scope)
    value = @params[:priority].to_s
    return scope.where(priority: nil) if value == 'none'
    return scope.where(priority: CrmTask.priorities[value]) if CrmTask.priorities.key?(value)

    scope
  end

  def filter_by_query(scope)
    query = @params[:q].to_s.strip
    return scope if query.blank?

    term = "%#{ActiveRecord::Base.sanitize_sql_like(query)}%"
    scope.left_joins(:contact)
         .where('crm_tasks.title ILIKE :term OR contacts.name ILIKE :term OR contacts.email ILIKE :term', term: term)
  end
end

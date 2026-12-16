# Filtra os agentes que já chegaram ao limite de conversas abertas na caixa de entrada.
#
# O limite vem da política de capacidade do agente (account_users.agent_capacity_policy_id)
# e da linha em inbox_capacity_limits para esta caixa. Agente sem política, ou com política
# sem limite para esta caixa, não tem limite.
#
# Regras de exclusão da política: conversas com uma das etiquetas excluídas, ou sem atividade
# há mais de N horas, não contam para o limite.
class AutoAssignment::AgentCapacityService
  pattr_initialize [:inbox!]

  # user_ids: ids de usuários (inteiros ou strings). Devolve os ids com vaga, no mesmo formato.
  def user_ids_with_capacity(user_ids)
    ids = Array(user_ids)
    return ids if ids.empty?

    full = full_user_ids(ids.map(&:to_i))
    return ids if full.empty?

    ids.reject { |id| full.include?(id.to_i) }
  end

  def within_capacity?(user_id)
    full_user_ids([user_id.to_i]).empty?
  end

  private

  def full_user_ids(user_ids)
    limits = limits_by_user(user_ids)
    return [] if limits.empty?

    limits.group_by { |_user_id, (policy, _limit)| policy }.flat_map do |policy, entries|
      counts = open_counts(policy, entries.map(&:first))
      entries.filter_map { |user_id, (_policy, limit)| user_id if counts.fetch(user_id, 0) >= limit }
    end
  end

  # { user_id => [policy, conversation_limit] } só para quem tem limite nesta caixa
  def limits_by_user(user_ids)
    rows = AccountUser.where(account_id: inbox.account_id, user_id: user_ids)
                      .where.not(agent_capacity_policy_id: nil)
                      .joins(agent_capacity_policy: :inbox_capacity_limits)
                      .where(inbox_capacity_limits: { inbox_id: inbox.id })
                      .pluck(:user_id, :agent_capacity_policy_id, 'inbox_capacity_limits.conversation_limit')
    return {} if rows.empty?

    policies = AgentCapacityPolicy.where(id: rows.map(&:second).uniq).index_by(&:id)
    rows.to_h { |user_id, policy_id, limit| [user_id, [policies[policy_id], limit]] }
  end

  def open_counts(policy, user_ids)
    scope = inbox.conversations.open.where(assignee_id: user_ids)
    scope = exclude_labels(scope, policy.excluded_labels)
    scope = exclude_stale(scope, policy.exclude_older_than_hours)
    scope.group(:assignee_id).count
  end

  def exclude_labels(scope, labels)
    return scope if labels.empty?

    labelled_ids = ActsAsTaggableOn::Tagging.joins(:tag)
                                            .where(taggable_type: 'Conversation', context: 'labels')
                                            .where('LOWER(tags.name) IN (?)', labels.map(&:downcase))
                                            .select(:taggable_id)
    scope.where.not(id: labelled_ids)
  end

  def exclude_stale(scope, hours)
    return scope unless hours.to_i.positive?

    scope.where('conversations.last_activity_at >= ?', hours.to_i.hours.ago)
  end
end

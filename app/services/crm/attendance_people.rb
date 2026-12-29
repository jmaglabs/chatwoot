# Who of the team has each conversation of Crm::Attendance: assigned to them,
# answered by them next to the assignee ("Também atendem"), or taken by them
# through an AI alert (a reply or "Assumir" acknowledges the handoff or the
# case) without being assigned.
#
# A handoff somebody attended says who has the conversation only while nobody
# is assigned to it: once it is passed on, the assignee has it. A case is a job
# of its own: whoever took it has it, also when the conversation is with
# someone else. Leaving the conversation leaves its alerts too
# (Crm::AttendanceHandover.pass_alerts).
module Crm::AttendancePeople
  # "Com a equipe" by person, for the summary on top and the filters: who has
  # how many (with the team and inbox filters, not the person one), and the
  # teams and inboxes of those conversations.
  def team_summary(filters = {}, query: nil, late: nil)
    all = searched(late_only(with_team, late), query)
    { agents: people_with_counts(searched(late_only(with_team(filters.except(:assignee_id)), late), query)),
      teams: named(@account.teams.where(id: all.where.not(team_id: nil).select(:team_id))),
      inboxes: named(@account.inboxes.where(id: all.select(:inbox_id))) }
  end

  # Who took each of these unassigned conversations through an AI alert, for
  # the "quem atende" block of its card: conversation id => { user:, at: }.
  def takers(conversation_ids)
    rows = taken_alerts.slice(*conversation_ids)
    users = @account.users.where(id: rows.values.map(&:first)).index_by(&:id)
    rows.each_with_object({}) do |(id, (person, at)), found|
      found[id] = { user: users[person], at: at } if users[person]
    end
  end

  private

  # What the person has, alone or with somebody else, also of a closed
  # conversation while an alert they took is not finished.
  def with_me
    mine_scope.or(in_hands(visible.where(id: taken_handoff_ids, assignee_id: [nil, @user.id])))
              .or(visible.where(id: taken_case_ids))
  end

  # Somebody else of the team has it too.
  def with_others(scope)
    scope.where.not(assignee_id: [nil, @user.id]).or(scope.where(id: also_with_others_ids))
  end

  def without_others(scope)
    scope.where(assignee_id: [nil, @user.id]).where.not(id: also_with_others_ids)
  end

  def also_with_others_ids
    @also_with_others_ids ||=
      ConversationCoAssignee.where(account_id: @account.id).where.not(user_id: @user.id).pluck(:conversation_id) |
      unresolved_cases.acknowledged.where(acknowledged_by_id: people_ids - [@user.id]).pluck(:conversation_id) |
      taken_people.reject { |_id, person| person == @user.id }.keys
  end

  def taken_handoff_ids
    paused_handoffs.where(status: 'acknowledged', acknowledged_by_id: @user.id).select(:conversation_id)
  end

  def taken_case_ids
    unresolved_cases.acknowledged.where(acknowledged_by_id: @user.id).select(:conversation_id)
  end

  def with_team(filters = {})
    scope = taken_scope.or(active.where(id: taken_people.keys)).where.not(id: with_me.select(:id))
    scope = of_person(scope, filters[:assignee_id]) if filters[:assignee_id].present?
    (Crm::Attendance::TEAM_FILTERS - [:assignee_id]).each { |key| scope = scope.where(key => filters[key]) if filters[key].present? }
    scope
  end

  def of_person(scope, person_id)
    taken = taken_people.select { |_id, person| person.to_s == person_id.to_s }.keys
    answering = @account.conversations.answered_by(person_id).select(:id)
    scope.where(id: answering).or(scope.where(id: taken))
  end

  # Active conversations assigned to nobody that a person took through an AI
  # alert: conversation id => [person id, when]. The newest taken handoff wins
  # (the one the card shows), else the newest taken case. Someone who left the
  # account has nothing any more: it waits for a person again.
  def taken_alerts
    @taken_alerts ||= begin
      unassigned = in_hands(active.where(assignee_id: nil)).select(:id)
      cases = unresolved_cases.acknowledged.where(acknowledged_by_id: people_ids, conversation_id: unassigned)
      handoffs = paused_handoffs.where(status: 'acknowledged', acknowledged_by_id: people_ids, conversation_id: unassigned)
      taken_by(cases).merge(taken_by(handoffs))
    end
  end

  def taken_by(scope)
    scope.reorder(:created_at, :id).pluck(:conversation_id, :acknowledged_by_id, :acknowledged_at)
         .to_h { |id, person, at| [id, [person, at]] }
  end

  def taken_people
    @taken_people ||= taken_alerts.transform_values(&:first)
  end

  def people_ids
    @people_ids ||= @account.account_users.pluck(:user_id)
  end

  # Most conversations first, then by name. A conversation counts for its
  # assignee and for each person who also answers it; one nobody is assigned
  # to counts for the person who took it.
  def people_with_counts(scope)
    counts = person_counts(scope)
    people = @account.users.where(id: counts.keys).to_a.sort_by { |user| [-counts[user.id], user.name.to_s.downcase] }
    people.map { |user| { id: user.id, name: user.name, avatar_url: user.avatar_url, count: counts[user.id] } }
  end

  # person id => how many conversations of the scope they have.
  def person_counts(scope)
    taken = scope.where(assignee_id: nil).pluck(:id).filter_map { |id| taken_people[id] }.tally
    counts = scope.where.not(assignee_id: nil).group(:assignee_id).count.merge(taken) { |_id, assigned, took| assigned + took }
    also = ConversationCoAssignee.where(conversation_id: scope.select(:id)).group(:user_id).count
    counts.merge(also) { |_id, own, answering| own + answering }
  end

  def named(scope)
    scope.order(:name).map { |item| { id: item.id, name: item.name } }
  end
end

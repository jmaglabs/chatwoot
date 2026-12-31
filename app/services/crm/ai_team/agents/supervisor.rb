# Supervisor do atendimento: how the service is right now, for the person who
# asks, in what that person may see (Crm::Attendance): the Fila (what
# nobody has), what the AI asks the team, who waits longest, the conversations late (customer waiting for
# hours), what the AI failed in the last 24 hours and the follow-ups late.
#
# No AI call: everything is counted in the database. It only suggests: the
# buttons open the Fila, the AI's requests, the conversations and the follow-ups; nothing changes
# alone, whatever the autonomy of the agent.
class Crm::AiTeam::Agents::Supervisor
  KIND = 'supervisor'.freeze
  # Conversations listed behind "Ver quem espera há mais tempo".
  SHOWN = 8
  # A customer waiting more than this is late (one of Crm::Attendance::LATE_HOURS).
  LATE_HOURS = 4
  VERY_LATE_HOURS = 24
  # Handoffs that mean the AI failed, not that it chose to pass the conversation.
  FAILURE_REASONS = %w[ai_unavailable tool_failed audio_unread photo_unread pdf_unread video_unread].freeze
  # A waiting follow-up step this late was not sent when it should.
  FOLLOWUP_GRACE = 15.minutes
  TOP_PEOPLE = 3

  def initialize(account:, user:)
    @account = account
    @user = user
  end

  def answer(question, **)
    numbers = build
    Crm::AiTeam::Reply.new(content: text(numbers).join("\n"), actions: actions(numbers, question),
                           payload: { numbers: numbers.except(:oldest) })
  end

  private

  def attendance
    @attendance ||= Crm::Attendance.new(account: @account, user: @user, administrator: administrator?)
  end

  def administrator?
    @administrator = @account.account_users.find_by(user_id: @user.id)&.administrator? == true if @administrator.nil?
    @administrator
  end

  def visible
    @visible ||= attendance.visible
  end

  def build
    {
      queue: attendance.conversations('queue').count,
      guidance: attendance.conversations('guidance').count,
      handoffs: attendance.conversations('guidance', type: 'handoff').count,
      cases: attendance.conversations('guidance', type: 'case').count,
      oldest: oldest,
      **late,
      **ai_failures,
      **followups
    }
  end

  # Of what waits for a person to take it: the Fila and the AI's requests.
  def oldest
    waiting = %w[queue guidance].map { |tab| visible.where(id: attendance.conversations(tab).select(:id)) }.reduce(:or)
    waiting.where.not(waiting_since: nil).reorder(waiting_since: :asc, id: :asc).includes(:inbox, :contact).limit(SHOWN).to_a
  end

  def late
    waiting = visible.where(status: %i[open pending])
    late = waiting.where(waiting_since: ..LATE_HOURS.hours.ago)
    names = @account.users.pluck(:id, :name).to_h
    people = late.where.not(assignee_id: nil).group(:assignee_id).count.sort_by { |id, count| [-count, id] }.first(TOP_PEOPLE)
    { late: late.count, very_late: waiting.where(waiting_since: ..VERY_LATE_HOURS.hours.ago).count,
      late_people: people.map { |id, count| { name: names[id] || '?', count: count } } }
  end

  def ai_failures
    since = 24.hours.ago
    handoffs = Crm::AiAlertScope.new(@account, @user).attendance_handoffs.where(created_at: since.., reason: FAILURE_REASONS)
    { ai_handoffs: handoffs.group(:reason).count, ai_errors: ai_errors(since) }
  end

  # Administrators see every AI error of the account, also the ones of no conversation, but none of an email;
  # others only the ones in conversations they see.
  def ai_errors(since)
    errors = CrmAiUsage.where(account_id: @account.id, status: 'error', created_at: since..)
    return errors.where(conversation_id: visible.select(:id)).count unless administrator?

    emails = @account.conversations.where(inbox_id: Conversations::ChannelRule.email_inbox_ids(@account))
    errors.where(conversation_id: nil).or(errors.where.not(conversation_id: emails.select(:id))).count
  end

  def followups
    runs = CrmFollowupRun.where(account_id: @account.id, conversation_id: visible.select(:id))
    { followups_late: runs.due(FOLLOWUP_GRACE.ago).count,
      followups_failed: runs.where(status: :failed, updated_at: 24.hours.ago..).count }
  end

  def text(numbers)
    [queue_line(numbers), guidance_line(numbers), oldest_line(numbers), late_line(numbers), ai_line(numbers), followup_line(numbers), '',
     next_step(numbers)].compact
  end

  def queue_line(numbers)
    return t('queue_empty') if numbers[:queue].zero?

    t('queue', count: numbers[:queue])
  end

  def guidance_line(numbers)
    return if numbers[:guidance].zero?

    t('guidance', count: numbers[:guidance], handoffs: numbers[:handoffs], cases: numbers[:cases])
  end

  def oldest_line(numbers)
    first = numbers[:oldest].first
    t('oldest', id: first.display_id, wait: wait_of(first)) if first
  end

  def late_line(numbers)
    return t('late_none', hours: LATE_HOURS) if numbers[:late].zero?

    line = t('late', count: numbers[:late], hours: LATE_HOURS, very_late: numbers[:very_late], very_hours: VERY_LATE_HOURS)
    people = numbers[:late_people].map { |person| "#{person[:name]} (#{person[:count]})" }
    people.any? ? "#{line} #{t('late_people', list: people.to_sentence)}" : line
  end

  def ai_line(numbers)
    handoffs = numbers[:ai_handoffs].values.sum
    return t('ai_ok') if handoffs.zero? && numbers[:ai_errors].zero?

    reasons = numbers[:ai_handoffs].sort_by { |_reason, count| -count }.map do |reason, count|
      "#{count} #{I18n.t("crm_ai_agents.handoff.reasons.#{reason}")}"
    end
    t('ai_failures', handoffs: handoffs, reasons: reasons.presence&.join('; ') || '-', errors: numbers[:ai_errors])
  end

  def followup_line(numbers)
    return if numbers[:followups_late].zero? && numbers[:followups_failed].zero?

    t('followups', late: numbers[:followups_late], failed: numbers[:followups_failed])
  end

  # The first that applies, the most urgent first.
  def next_step(numbers)
    steps = { 'very_late' => numbers[:very_late], 'guidance' => numbers[:guidance], 'queue' => numbers[:queue], 'late' => numbers[:late],
              'ai' => numbers[:ai_handoffs].values.sum + numbers[:ai_errors],
              'followups' => numbers[:followups_late] + numbers[:followups_failed] }
    t("next_step.#{steps.find { |_key, count| count.positive? }&.first || 'all_good'}")
  end

  def late_link(numbers)
    return unless numbers[:late].positive?

    { type: 'link', label: t('actions.open_late'), route: 'crm_attendance', query: { tab: 'late', late: LATE_HOURS } }
  end

  def actions(numbers, question)
    [
      { type: 'link', label: t('actions.open_queue'), route: 'crm_attendance', query: { tab: 'queue' } },
      ({ type: 'link', label: t('actions.open_guidance'), route: 'crm_attendance', query: { tab: 'guidance' } } if numbers[:guidance].positive?),
      oldest_list(numbers),
      late_link(numbers),
      followup_link(numbers),
      { type: 'schedule', label: I18n.t('crm_ai_team.actions.schedule_daily', hour: 8), agent_kind: KIND,
        prompt: question.to_s.truncate(CrmAiTeamSchedule.columns_hash['prompt'].limit), hour: 8 }
    ].compact
  end

  def oldest_list(numbers)
    return if numbers[:oldest].empty?

    items = numbers[:oldest].map do |conversation|
      { name: "##{conversation.display_id} · #{conversation.contact&.name.presence || '?'}",
        detail: [conversation.inbox&.name, wait_of(conversation)].compact.join(' · '),
        route: 'inbox_conversation', params: { conversation_id: conversation.display_id } }
    end
    { type: 'list', label: t('actions.oldest'), items: items }
  end

  def followup_link(numbers)
    return if numbers[:followups_late].zero? && numbers[:followups_failed].zero?

    { type: 'link', label: t('actions.open_followups'), route: 'crm_followups' }
  end

  # "há 35 min", "há 3 h", "há 2 dias".
  def wait_of(conversation)
    Crm::AiTeam.waited(conversation.waiting_since)
  end

  def t(key, **)
    I18n.t("crm_ai_team.supervisor.#{key}", **)
  end
end

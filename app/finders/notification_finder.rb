class NotificationFinder
  attr_reader :current_user, :current_account, :params

  RESULTS_PER_PAGE = 15

  # Reasons of the unified Caixa de Entrada filter. ai_handoff, waiting and
  # followup_today are not notification types: they match conversations with
  # an open AI handoff, waiting for a reply, or with a follow-up step due
  # today (in the user's time zone, params[:timezone]).
  REASON_TYPES = {
    'new_message' => %w[assigned_conversation_new_message participating_conversation_new_message],
    'new_conversation' => %w[conversation_creation],
    'assignment' => %w[conversation_assignment conversation_taken_over conversation_invite],
    'mention' => %w[conversation_mention],
    'sla' => %w[sla_missed_first_response sla_missed_next_response sla_missed_resolution],
    'reminder' => %w[conversation_reminder],
    'call' => %w[voice_call_missed]
  }.freeze
  CONVERSATION_REASONS = %w[ai_handoff waiting followup_today].freeze
  REASONS = (REASON_TYPES.keys + CONVERSATION_REASONS).freeze
  CHANNELS = %w[email conversation].freeze

  def initialize(current_user, current_account, params = {})
    @current_user = current_user
    @current_account = current_account
    @params = params
    set_up
  end

  def notifications
    @notifications.page(current_page).per(RESULTS_PER_PAGE).order(last_activity_at: sort_order)
  end

  # The badge of the sidebar: every unread notification of the user, whatever
  # tab or filter of the Caixa de Entrada is open.
  def unread_count
    @unfiltered_notifications.where(read_at: nil).count
  end

  def count
    @notifications.count
  end

  # Conversations behind the notifications (one conversation can have many).
  def conversation_ids
    @notifications.where(primary_actor_type: 'Conversation').distinct.pluck(:primary_actor_id)
  end

  # Conversations of a page with a follow-up step due today: the card of the
  # Caixa de Entrada uses it to keep the "Follow-up hoje" filter in real time.
  def followup_today_conversation_ids(conversation_ids)
    return [] if conversation_ids.blank?

    reason_conversation_ids('followup_today').where(conversation_id: conversation_ids).distinct.pluck(:conversation_id)
  end

  def accessible_conversation_ids(conversation_ids)
    return conversation_ids if conversation_ids.blank? || all_conversations_accessible?

    accessible_conversations.where(id: conversation_ids).pluck(:id)
  end

  def conversation_accessible?(conversation_id)
    accessible_conversation_ids([conversation_id]).include?(conversation_id)
  end

  private

  def set_up
    find_all_notifications
    filter_snoozed_notifications
    @unfiltered_notifications = @notifications
    filter_by_channel
    filter_by_inbox
    filter_by_reasons
    filter_assigned_to_me
    filter_read_notifications
  end

  def find_all_notifications
    @notifications = current_user.notifications.where(account_id: @current_account.id)
  end

  def all_conversations_accessible?
    account_user&.administrator?
  end

  def accessible_conversations
    conversations = @current_account.conversations
    return conversations if account_user&.administrator?

    open_to_user = conversations.where(inbox_id: current_user.inboxes.where(account_id: @current_account.id).select(:id))
                                .or(conversations.where(team_id: current_user.teams.where(account_id: @current_account.id).select(:id)))
    Conversations::RoleScope.new(account_user).apply(open_to_user)
  end

  def account_user
    @account_user ||= @current_account.account_users.find_by(user_id: current_user.id)
  end

  def filter_snoozed_notifications
    @notifications = @notifications.where(snoozed_until: nil) unless type_included?('snoozed')
  end

  def filter_read_notifications
    @notifications = @notifications.where(read_at: nil) unless type_included?('read')
  end

  def account_conversation_ids
    Conversation.where(account_id: @current_account.id)
  end

  def conversation_notifications(conversations)
    @notifications.where(primary_actor_type: 'Conversation', primary_actor_id: conversations.select(:id))
  end

  def filter_by_channel
    channel = params[:channel].to_s
    return unless CHANNELS.include?(channel)

    email_inboxes = @current_account.inboxes.where(channel_type: 'Channel::Email').select(:id)
    conversations = account_conversation_ids
    conversations = channel == 'email' ? conversations.where(inbox_id: email_inboxes) : conversations.where.not(inbox_id: email_inboxes)
    @notifications = conversation_notifications(conversations)
  end

  def filter_by_inbox
    return if params[:inbox_id].blank?

    inbox = @current_account.inboxes.find_by(id: params[:inbox_id])
    @notifications = inbox ? conversation_notifications(account_conversation_ids.where(inbox_id: inbox.id)) : @notifications.none
  end

  def filter_by_reasons
    reasons = Array(params[:reasons]).map(&:to_s) & REASONS
    return if reasons.empty?

    types = reasons.flat_map { |reason| REASON_TYPES.fetch(reason, []) }
    conditions = []
    conditions << Notification.where(notification_type: types) if types.any?
    (reasons & CONVERSATION_REASONS).each do |reason|
      conditions << Notification.where(primary_actor_type: 'Conversation', primary_actor_id: reason_conversation_ids(reason))
    end
    @notifications = @notifications.and(conditions.reduce { |all, condition| all.or(condition) })
  end

  def reason_conversation_ids(reason)
    case reason
    when 'ai_handoff' then ai_alert_conversation_ids
    when 'waiting' then waiting_conversation_ids
    when 'followup_today'
      CrmFollowupRun.active.where(account_id: @current_account.id, wake_at: today_range).select(:conversation_id)
    end
  end

  # The conversations the team has to look at, as in the summary of the page.
  def waiting_conversation_ids
    account_conversation_ids.where(status: Conversations::PendingRule.team_statuses(@current_account))
                            .where.not(waiting_since: nil).select(:id)
  end

  # "Alertas da IA": conversations the AI passed to people that nobody attended
  # yet, and conversations with a case the AI opened that nobody took yet.
  def ai_alert_conversation_ids
    conversations = Conversation.where(account_id: @current_account.id)
    conversations.where(id: CrmAiHandoff.alerts.where(account_id: @current_account.id).select(:conversation_id))
                 .or(conversations.where(id: SupportCase.unacknowledged.select(:conversation_id)))
                 .select(:id)
  end

  def today_range
    Time.current.in_time_zone(time_zone).all_day
  end

  def time_zone
    ActiveSupport::TimeZone[params[:timezone].to_s] || Time.zone
  end

  # The conversations the user answers: as the assignee or in "Também
  # atendem", the same rule as the Minhas tab and its counter.
  def filter_assigned_to_me
    return unless ActiveModel::Type::Boolean.new.cast(params[:assigned_to_me])

    @notifications = conversation_notifications(account_conversation_ids.answered_by(current_user))
  end

  def type_included?(type)
    (params[:includes] || []).include?(type)
  end

  def current_page
    params[:page] || 1
  end

  def sort_order
    params[:sort_order] || :desc
  end
end

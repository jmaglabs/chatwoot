class Api::V1::Accounts::NotificationsController < Api::V1::Accounts::BaseController
  RESULTS_PER_PAGE = 15
  BULK_LIMIT = 100
  BULK_ACTIONS = %w[read unread delete].freeze
  include DateRangeHelper

  before_action :fetch_notification, only: [:update, :destroy, :snooze, :unread]
  before_action :ensure_conversation_access, only: [:update, :snooze, :unread]
  before_action :set_primary_actor, only: [:read_all]
  before_action :set_current_page, only: [:index]

  def index
    @notifications = notification_finder.notifications
    @accessible_conversation_ids = accessible_conversation_ids(@notifications)
    @ai_handoff_conversation_ids = ai_handoff_conversation_ids(@notifications)
    @followup_today_conversation_ids = notification_finder.followup_today_conversation_ids(page_conversation_ids(@notifications)).to_set
    @unread_count = notification_finder.unread_count
    @count = notification_finder.count
  end

  def read_all
    # rubocop:disable Rails/SkipsModelValidations
    if @primary_actor
      current_user.notifications.where(account_id: current_account.id, primary_actor: @primary_actor, read_at: nil)
                  .update_all(read_at: DateTime.now.utc)
    else
      current_user.notifications.where(account_id: current_account.id, read_at: nil).update_all(read_at: DateTime.now.utc)
    end
    # rubocop:enable Rails/SkipsModelValidations
    head :ok
  end

  def update
    @notification.update(read_at: DateTime.now.utc)
    render json: @notification
  end

  def unread
    @notification.update(read_at: nil)
    render json: @notification
  end

  def destroy
    @notification.destroy
    head :ok
  end

  def destroy_all
    if params[:type] == 'read'
      ::Notification::DeleteNotificationJob.perform_later(Current.user, Current.account, type: :read)
    else
      ::Notification::DeleteNotificationJob.perform_later(Current.user, Current.account, type: :all)
    end
    head :ok
  end

  # Selection of the Caixa de Entrada: one request for up to 100 notifications
  # of the current user in this account. Each record is updated on its own so
  # the other open tabs get the realtime event.
  def bulk_update
    return head :unprocessable_entity unless BULK_ACTIONS.include?(params[:bulk_action].to_s)

    notifications = bulk_notifications
    notifications.each { |notification| apply_bulk_action(notification, params[:bulk_action].to_s) }
    render json: { ids: notifications.map(&:id), unread_count: notification_finder.unread_count }
  end

  def unread_count
    @unread_count = notification_finder.unread_count
    render json: @unread_count
  end

  # Panel at the top of the Caixa de Entrada (numbers and small charts).
  def summary
    render json: Notification::InboxSummaryService.new(Current.user, Current.account, params.permit(:timezone)).perform
  end

  def snooze
    updated_meta = (@notification.meta || {}).merge('last_snoozed_at' => nil)
    @notification.update(snoozed_until: parse_date_time(params[:snoozed_until].to_s), meta: updated_meta) if params[:snoozed_until]
    render json: @notification
  end

  private

  def bulk_notifications
    ids = Array(params[:ids]).first(BULK_LIMIT).map(&:to_i)
    notifications = current_user.notifications.where(account_id: Current.account.id, id: ids).to_a
    # read/unread follow the same access rule of the single actions;
    # deleting only removes the user's own notification, as destroy does.
    return notifications if params[:bulk_action].to_s == 'delete'

    notifications.select { |notification| primary_actor_accessible?(notification.primary_actor_type, notification.primary_actor_id) }
  end

  def apply_bulk_action(notification, action)
    case action
    when 'read' then notification.update(read_at: DateTime.now.utc) unless notification.read_at
    when 'unread' then notification.update(read_at: nil) if notification.read_at
    when 'delete' then notification.destroy
    end
  end

  def set_primary_actor
    return unless params[:primary_actor_type]
    return unless Notification::PRIMARY_ACTORS.include?(params[:primary_actor_type])

    @primary_actor = params[:primary_actor_type].safe_constantize.where(account_id: Current.account.id).find(params[:primary_actor_id])
    raise ActiveRecord::RecordNotFound unless primary_actor_accessible?(params[:primary_actor_type], @primary_actor.id)
  end

  def fetch_notification
    @notification = current_user.notifications.where(account_id: Current.account.id).find(params[:id])
  end

  def ensure_conversation_access
    raise ActiveRecord::RecordNotFound unless primary_actor_accessible?(@notification.primary_actor_type, @notification.primary_actor_id)
  end

  def primary_actor_accessible?(primary_actor_type, primary_actor_id)
    primary_actor_type != 'Conversation' || notification_finder.conversation_accessible?(primary_actor_id)
  end

  def page_conversation_ids(notifications)
    notifications.filter_map { |notification| notification.primary_actor_id if notification.primary_actor_type == 'Conversation' }.uniq
  end

  def accessible_conversation_ids(notifications)
    notification_finder.accessible_conversation_ids(page_conversation_ids(notifications)).to_set
  end

  # Conversations of this page that the AI passed to a person and nobody
  # attended yet: the card of the Caixa de Entrada shows a badge for them.
  def ai_handoff_conversation_ids(notifications)
    conversation_ids = page_conversation_ids(notifications)
    return Set.new if conversation_ids.empty?

    CrmAiHandoff.alerts.where(account_id: Current.account.id, conversation_id: conversation_ids).pluck(:conversation_id).to_set
  end

  def set_current_page
    @current_page = params[:page] || 1
  end

  def notification_finder
    @notification_finder ||= NotificationFinder.new(Current.user, Current.account, params)
  end
end

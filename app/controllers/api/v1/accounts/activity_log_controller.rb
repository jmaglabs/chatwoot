# Análise > Registro de atividades: everything people and the AI did in the account, newest first
# (see ActivityLog::Timeline). Administrators only, since it spans every inbox and funnel.
#   GET /activity_log ?since=YYYY-MM-DD&until=YYYY-MM-DD (the last 30 days when left out; at most 366 days)
#                     &type=service|calls|sales|ai_work|social|settings|deletions
#                     &who=people|ai|automation|user-<id>|agent-<id>
#                     &q= &records[]= (search in the settings, see AuditLogs::Search)
#                     &cursor= (meta.next_cursor of the page before)
class Api::V1::Accounts::ActivityLogController < Api::V1::Accounts::BaseController
  DATE_FORMAT = /\A\d{4}-\d{2}-\d{2}\z/
  DEFAULT_DAYS = 30
  MAX_DAYS = 366

  # The record of the whole account, whatever the system.
  account_system :any
  before_action :check_admin_authorization?

  def show
    since = day(:since, today - (DEFAULT_DAYS - 1))
    until_date = day(:until, today)
    return render json: { error: 'invalid_period' }, status: :unprocessable_entity unless valid_period?(since, until_date)

    log = ActivityLog::Timeline.new(Current.account, period: since.in_time_zone(zone)...(until_date + 1).in_time_zone(zone), **filters)
    render json: { payload: log.rows, meta: { next_cursor: log.next_cursor, since: since, until: until_date, authors: authors } }
  end

  private

  def filters
    { type: params[:type], who: params[:who], query: params[:q], records: params[:records], cursor: params[:cursor] }
  end

  # The choices of "Quem fez", with the first page only.
  def authors
    ActivityLog::Authors.of(Current.account) if params[:cursor].blank?
  end

  def day(key, default)
    return default if params[key].blank?

    Date.iso8601(params[key].to_s) if DATE_FORMAT.match?(params[key].to_s)
  rescue Date::Error
    nil
  end

  def valid_period?(since, until_date)
    since && until_date && since <= until_date && (until_date - since).to_i < MAX_DAYS
  end

  def zone
    @zone ||= Crm::Ai::Budget.timezone_for(Current.account)
  end

  def today
    @today ||= Time.current.in_time_zone(zone).to_date
  end
end

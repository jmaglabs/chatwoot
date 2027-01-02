# Automatic retention (LGPD) of the account. Administrators only.
#
# GET ?months=36 → settings, how many contacts would be anonymized with those
#   months (default: the saved ones) and the last daily run. Read-only.
# PATCH { enabled, months } → saves; the change goes to the audit log.
class Api::V1::Accounts::Lgpd::RetentionController < Api::V1::Accounts::BaseController
  # The privacy of the company's data, whatever the system.
  account_system :any
  before_action { authorize :lgpd, :manage? }

  def show
    render json: payload(params[:months])
  end

  def update
    before = Lgpd::Retention.settings(Current.account)
    months = params.key?(:months) ? Lgpd::Retention.valid_months(params[:months]) : before[:months]
    return render json: { error: 'invalid_months' }, status: :unprocessable_entity unless months

    enabled = params.key?(:enabled) ? ActiveModel::Type::Boolean.new.cast(params[:enabled]) || false : before[:enabled]
    Current.account.update!(lgpd_retention_enabled: enabled, lgpd_retention_months: months)
    audit(before, { enabled: enabled, months: months })
    render json: payload
  end

  private

  def payload(months = nil)
    settings = Lgpd::Retention.settings(Current.account)
    retention = Lgpd::Retention.new(Current.account, months: months || settings[:months])
    { **settings, eligible_count: retention.count, cutoff: retention.cutoff.to_i, preview_months: Lgpd::Retention.valid_months(months),
                  min_months: Lgpd::Retention::MIN_MONTHS, max_months: Lgpd::Retention::MAX_MONTHS, daily_limit: Lgpd::Retention::DAILY_LIMIT,
                  last_run: last_run }
  end

  def last_run
    run = CrmAiBackgroundRun.where(account_id: Current.account.id, kind: Lgpd::Retention::KIND).recent_first.first
    run && { status: run.display_status, started_at: run.started_at.to_i, items_processed: run.items_processed }
  end

  def audit(before, after)
    changes = before.keys.each_with_object({}) do |key, result|
      result[key.to_s] = [before[key], after[key]] if before[key] != after[key]
    end
    # Turning it on: the log also says which period is in force.
    changes['months'] ||= [after[:months], after[:months]] if changes.key?('enabled') && after[:enabled]
    AuditLogs::Recorder.lgpd_retention(Current.account, Current.user, request.remote_ip, changes) if changes.any?
  end
end

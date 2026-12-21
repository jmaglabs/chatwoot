# The anonymized contacts of the account (LGPD): only IDs, who, when, why and
# the counts. Administrators only.
class Api::V1::Accounts::Lgpd::AnonymizationsController < Api::V1::Accounts::BaseController
  LIMIT = 100

  before_action { authorize :lgpd, :manage? }

  def index
    scope = LgpdAnonymization.where(account_id: Current.account.id)
    render json: { payload: scope.includes(:requested_by).recent_first.limit(LIMIT).map(&:as_payload),
                   done_count: scope.done.count }
  end
end

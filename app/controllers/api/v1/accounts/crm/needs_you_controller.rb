# What waits for the person on "Precisa de você", in numbers only. Anyone of the
# account may ask: each part counts zero without the permission of its list
# (see Crm::NeedsYouSummary).
class Api::V1::Accounts::Crm::NeedsYouController < Api::V1::Accounts::Crm::BaseController
  # Every system has its "Precisa de você": each part counts only for who has its system.
  account_system :any

  def show
    raise Pundit::NotAuthorizedError unless Current.account_user

    render json: Crm::NeedsYouSummary.new(Current.account_user).counts
  end
end

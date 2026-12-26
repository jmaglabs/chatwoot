# The card "Andamento" of the Visão geral (see BackgroundWork). Anyone of the
# account may ask: the answer has only what the person may see, and available
# false tells the screen not to ask again.
class Api::V1::Accounts::BackgroundWorksController < Api::V1::Accounts::BaseController
  def index
    work = BackgroundWork.new(account: Current.account, user: Current.user, account_user: Current.account_user)
    render json: { available: work.available?, items: work.items }
  end
end

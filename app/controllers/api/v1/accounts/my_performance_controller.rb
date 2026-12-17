# "Meu desempenho" of the Visão geral. Always the signed-in user: any user id
# sent in the request is ignored, so every role (agent, admin, custom role)
# sees only their own CSAT and numbers here.
class Api::V1::Accounts::MyPerformanceController < Api::V1::Accounts::BaseController
  def show
    render json: performance.summary
  end

  def ratings
    render json: performance.ratings_page(params[:page])
  end

  private

  def performance
    Reports::MyPerformance.new(Current.user, Current.account, params[:period])
  end
end

# Feed de Atividades (read only). `group` narrows to one kind of activity
# (tasks, ai, leads, followups); `page` loads older entries.
class Api::V1::Accounts::Crm::ActivitiesController < Api::V1::Accounts::Crm::BaseController
  def index
    authorize :crm_activity, :index?
    @feed = Crm::ActivityFeed.new(account: Current.account, group: params[:group], page: params[:page])
  end
end

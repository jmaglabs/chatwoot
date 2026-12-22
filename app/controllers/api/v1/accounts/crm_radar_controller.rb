class Api::V1::Accounts::CrmRadarController < Api::V1::Accounts::BaseController
  WAIT_HOURS = [4, 24, 48].freeze

  def show
    raise Pundit::NotAuthorizedError unless current_user.is_a?(User)

    authorize Conversation, :index?, policy_class: CrmAttendancePolicy

    hours = Integer(params[:hours], exception: false)
    hours = 24 unless WAIT_HOURS.include?(hours)
    @conversations = permitted_conversations.where(status: [:open, :pending], waiting_since: ..hours.hours.ago)
                                            .includes(:contact, :assignee, :inbox, :team)
                                            .order(:waiting_since, :id).page(params[:page]).per(25)
    @who = Crm::AttendanceWho.new(Current.account, @conversations.to_a).details
  end

  private

  def permitted_conversations
    Conversations::PermissionFilterService.new(Current.account.conversations, current_user, Current.account).perform
  end
end

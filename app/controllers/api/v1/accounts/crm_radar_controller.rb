class Api::V1::Accounts::CrmRadarController < Api::V1::Accounts::BaseController
  WAIT_HOURS = [4, 24, 48].freeze

  def show
    raise Pundit::NotAuthorizedError unless current_user.is_a?(User)

    authorize Conversation, :index?, policy_class: CrmAttendancePolicy

    @conversations = late_conversations.includes(:contact, :assignee, :inbox, :team)
                                       .order(:waiting_since, :id).page(params[:page]).per(25)
    @who = Crm::AttendanceWho.new(Current.account, @conversations.to_a).details
  end

  private

  # Waiting longer than the chosen hours, with the same search as the other
  # tabs of Atendimento (?q=).
  def late_conversations
    hours = Integer(params[:hours], exception: false)
    hours = 24 unless WAIT_HOURS.include?(hours)
    late = permitted_conversations.where(status: [:open, :pending], waiting_since: ..hours.hours.ago)
    Crm::AttendanceSearch.new(Current.account, params[:q]).apply(late)
  end

  # Without the emails and the phone calls, as in the other tabs: they live in
  # the Webmail and in Ligações (the calls to return).
  def permitted_conversations
    conversations = Conversations::ChannelRule.channels(Current.account.conversations, Current.account)
    Conversations::PermissionFilterService.new(conversations, current_user, Current.account).perform
  end
end

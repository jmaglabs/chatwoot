# Greeting, ready questions and fixed menu of a Facebook page on Messenger, in the settings of the inbox.
# Administrators only.
#
#   PATCH messenger_profile: { enabled:, greeting:, questions: [], menu: [{ title:, url: }] } takes the place of the one before.
class Api::V1::Accounts::Inboxes::MessengerProfilesController < Api::V1::Accounts::BaseController
  # What only a new login to the page solves.
  RECONNECT = %i[disconnected permission gone].freeze

  before_action :fetch_inbox

  def show
    render json: { payload: profile.settings }
  end

  def update
    profile.update(params.permit(messenger_profile: [:enabled, :greeting, { questions: [], menu: [:title, :url] }]).require(:messenger_profile))
    show
  rescue Facebook::MessengerProfile::Invalid => e
    render json: { message: e.message }, status: :unprocessable_entity
  rescue Instagram::GraphClient::Error => e
    render json: { message: I18n.t("messenger_profile.errors.#{e.kind}"), reconnect: RECONNECT.include?(e.kind) }, status: :unprocessable_entity
  end

  private

  def profile
    @profile ||= Facebook::MessengerProfile.new(@inbox.channel)
  end

  def fetch_inbox
    @inbox = Current.account.inboxes.where(channel_type: 'Channel::FacebookPage').find(params[:inbox_id])
    authorize @inbox, :update?
  end
end

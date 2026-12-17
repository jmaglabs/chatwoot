# Public page of a conversation video call: the contact opens /video-call/:token in the browser,
# without login. The page only gets what it needs to join (no conversation or contact data).
class VideoCallsController < ActionController::Base # rubocop:disable Rails/ApplicationController
  before_action :set_headers

  def show
    call = ConversationVideoCall.find_usable_by_token(params[:token])
    @global_config = GlobalConfig.get('LOGO_THUMBNAIL', 'BRAND_NAME', 'INSTALLATION_NAME')
    @video_call_config = {
      token: call ? params[:token] : nil,
      available: call.present?,
      agentName: call&.created_by&.available_name,
      iceServers: call ? ConversationVideoCall.ice_servers : []
    }
    render layout: false, status: call ? :ok : :not_found
  end

  private

  # The token is in the URL: keep it out of referrers, caches and search engines.
  def set_headers
    response.headers['Referrer-Policy'] = 'no-referrer'
    response.headers['X-Robots-Tag'] = 'noindex, nofollow'
    response.headers['Cache-Control'] = 'no-store'
  end
end

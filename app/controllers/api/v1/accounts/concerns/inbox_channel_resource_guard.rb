# A channel or WhatsApp provider turned off in Super Admin > Recursos cannot
# get new inboxes (403 module_disabled); inboxes that already exist keep working.
# Runs right after check_authorization, before the channel is built.
module Api::V1::Accounts::Concerns::InboxChannelResourceGuard
  extend ActiveSupport::Concern

  included do
    before_action :ensure_channel_module!, if: -> { action_name == 'create' }
  end

  private

  def ensure_channel_module!
    channel = params[:channel]
    # A channel sent as text or left out would break inbox creation with a 500.
    unless channel.is_a?(ActionController::Parameters)
      return render json: { error: 'channel must be an object with a type' }, status: :unprocessable_entity
    end

    name = AccountModules.channel_module(channel[:type], channel[:provider])
    ensure_account_module!(name) if name
  end
end

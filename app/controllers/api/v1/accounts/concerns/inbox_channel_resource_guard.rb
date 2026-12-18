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
    return unless channel.respond_to?(:[])

    name = AccountModules.channel_module(channel[:type], channel[:provider])
    ensure_account_module!(name) if name
  end
end

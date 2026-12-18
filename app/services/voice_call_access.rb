# Whether calls exist for a person in an account: an inbox they can open where
# customers can call, by phone (Twilio) or by WhatsApp (module on and the inbox
# set to receive calls). Where this is false, the numbers of calls stay hidden.
class VoiceCallAccess
  def initialize(account, user)
    @account = account
    @user = user
  end

  def available?
    inboxes.exists?(channel_type: 'Channel::TwilioVoice') || whatsapp_calls?
  end

  private

  def whatsapp_calls?
    return false unless AccountModules.enabled?(@account, 'whatsapp_calls')

    channels = Channel::Whatsapp.where(account_id: @account.id, provider: 'whatsapp_cloud')
                                .where("provider_config->>'receive_voice_calls' = 'true'")
    inboxes.exists?(channel_type: 'Channel::Whatsapp', channel_id: channels.select(:id))
  end

  def inboxes
    administrator? ? @account.inboxes : @user.inboxes.where(account_id: @account.id)
  end

  def administrator?
    @user.account_users.find_by(account_id: @account.id)&.administrator?
  end
end

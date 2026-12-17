# Whether Meta still accepts the access token of a WhatsApp Cloud inbox.
#
# Error 190 on a Graph API call (token expired, revoked or changed password)
# marks the inbox as needing a new token, through Reauthorizable: the inbox
# shows the reconnect warning and the administrators get the usual email once.
# The next Graph API call that works drops the mark by itself, and so does
# saving the inbox with a new token (InboxesController calls reauthorized!).
# Other reasons to reconnect (embedded signup still pending) are not touched
# by a working call.
module WhatsappMetaTokenStatus
  extend ActiveSupport::Concern

  def meta_token_rejected?
    ::Redis::Alfred.exists?(meta_token_rejected_key)
  rescue StandardError
    false
  end

  def meta_token_rejected!
    return if meta_token_rejected? && reauthorization_required?

    ::Redis::Alfred.set(meta_token_rejected_key, Time.current.to_i)
    prompt_reauthorization!
  rescue StandardError => e
    Rails.logger.warn("[WHATSAPP] token mark not saved channel_id=#{id}: #{e.class}")
  end

  def meta_token_accepted!
    reauthorized! if meta_token_rejected?
  rescue StandardError => e
    Rails.logger.warn("[WHATSAPP] token mark not cleared channel_id=#{id}: #{e.class}")
  end

  def reauthorized!
    ::Redis::Alfred.delete(meta_token_rejected_key)
    super
  end

  private

  def meta_token_rejected_key
    format(::Redis::Alfred::WHATSAPP_META_TOKEN_REJECTED, channel_id: id)
  end
end

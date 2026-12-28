# When somebody who already talks to the page clicks an ad, Messenger tells the click in an event of its own, and the message
# they write next comes without it. The click waits here for that message.
# https://developers.facebook.com/docs/messenger-platform/reference/webhook-events/messaging_referrals
class Facebook::AdClick
  KEPT_FOR = 1.day

  pattr_initialize [:inbox!, :person_id!]

  def keep(referral)
    Redis::Alfred.setex(key, referral.to_json, KEPT_FOR) if referral.present? && referral[:ad_id].present?
  end

  # The referral of the click, once, or nil.
  def take
    referral = Redis::Alfred.get(key)
    return if referral.nil?

    Redis::Alfred.delete(key)
    JSON.parse(referral).with_indifferent_access
  end

  private

  def key
    format(Redis::Alfred::FACEBOOK_AD_CLICK, inbox_id: inbox.id, person_id: person_id)
  end
end

# Tells the members of a "Ligação (Twilio)" inbox about a received call nobody
# answered, once per call. The conversation of a call is not listed in Conversas,
# so this notice, which opens the call in Ligações, is how people outside the
# system hear about it. Each person chooses e-mail and push in Perfil > Notificações.
class TwilioVoice::MissedCallNoticeJob < ApplicationJob
  queue_as :default

  def perform(call_id)
    call = TwilioVoiceCall.find_by(id: call_id)
    return if call.blank? || !claim!(call)

    call.inbox.members.each do |user|
      NotificationBuilder.new(notification_type: 'voice_call_missed', user: user, account: call.account,
                              primary_actor: call.conversation, secondary_actor: call).perform
    end
  end

  private

  def claim!(call)
    call.with_lock do
      next false unless call.missed_notice_due?

      call.update!(details: call.details.merge('missed_notice_at' => Time.current.to_i))
    end
  end
end

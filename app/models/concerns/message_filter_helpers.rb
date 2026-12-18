module MessageFilterHelpers
  extend ActiveSupport::Concern

  def reportable?
    incoming? || outgoing?
  end

  def webhook_sendable?
    incoming? || outgoing? || template?
  end

  def slack_hook_sendable?
    incoming? || outgoing? || template?
  end

  def notifiable?
    ((incoming? || outgoing?) && !private?) || call_permission_reply?
  end

  # Notice with the customer's answer to a WhatsApp call permission request (Whatsapp::VoiceCalls::PermissionReply).
  def call_permission_reply?
    activity? && call_permission_attributes['type'] == 'reply'
  end

  def call_permission_attributes
    content_attributes['whatsapp_call_permission'] || {}
  end

  def conversation_transcriptable?
    (incoming? || outgoing?) && !forwarded?
  end

  def email_reply_summarizable?
    incoming? || outgoing? || input_csat?
  end

  def instagram_story_mention?
    inbox.instagram? && try(:content_attributes)[:image_type] == 'story_mention'
  end
end

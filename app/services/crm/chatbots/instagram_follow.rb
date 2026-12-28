# Whether the customer follows the Instagram profile of the inbox, for the
# conditions of a chatbot. Instagram only tells it about who wrote to the profile.
#
# The answer is kept on the contact. The Runner refreshes it before it locks the
# run, so a flow that asks to follow sees who has just followed.
class Crm::Chatbots::InstagramFollow
  ATTRIBUTE = 'social_instagram_is_user_follow_business'.freeze
  RULE = 'instagram_follow'.freeze

  pattr_initialize :conversation

  # Without an answer (another channel, or Instagram did not say) the customer
  # counts as a follower: nobody gets stuck on a request they cannot fulfil.
  def follows?
    !instagram? || conversation.contact.additional_attributes.to_h[ATTRIBUTE] != false
  end

  # flow: the one in progress. The customer may also go on to another live one.
  def refresh(flow)
    return unless instagram? && ([flow] + live_flows).any? { |item| asks?(item) }

    answer = client.get(conversation.contact_inbox.source_id, fields: 'is_user_follow_business')['is_user_follow_business']
    keep(answer) if answer.in?([true, false])
  rescue Instagram::GraphClient::Error => e
    Rails.logger.info("[Crm::Chatbots] conversation #{conversation.id}: follow not checked (#{e.kind})")
  end

  private

  def instagram?
    conversation.inbox.channel_type == 'Channel::Instagram'
  end

  def client
    Instagram::GraphClient.new(conversation.inbox.channel)
  end

  def live_flows
    CrmChatbot.live.where(account_id: conversation.account_id).includes(:published_version).map { |chatbot| chatbot.published_version.flow }
  end

  def asks?(flow)
    Crm::Chatbots::Flow.new(flow).blocks.each_value.any? do |block|
      block['type'] == 'condition' && block['rules'].any? { |rule| rule['type'] == RULE }
    end
  end

  def keep(answer)
    contact = conversation.contact.reload
    attributes = contact.additional_attributes.to_h
    contact.update!(additional_attributes: attributes.merge(ATTRIBUTE => answer)) if attributes[ATTRIBUTE] != answer
  end
end

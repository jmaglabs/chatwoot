# "Só o atribuído responde" (Conversations::ReplyRule) for every endpoint that
# sends something to the customer in the name of a person: messages, Flows,
# payment requests, contact info requests, location and contact cards. Only
# the people the conversation is assigned to answer. The access token of an
# administrator (integrations such as n8n) is not held to it, and neither are
# agent bots (no Current.user).
module ReplyRuleGuard
  extend ActiveSupport::Concern

  private

  def ensure_reply_allowed!
    return if admin_access_token?

    refusal = Conversations::ReplyRule.new(conversation: @conversation, user: Current.user).refusal
    return if refusal.nil?

    render json: { error: I18n.t("conversations.reply_rule.#{refusal}", name: @conversation.assignee&.name.to_s), reason: refusal },
           status: :forbidden
  end

  def admin_access_token?
    authenticate_by_access_token? && Current.account_user&.administrator?
  end
end

# "Só o atribuído responde" (Conversations::ReplyRule) for every endpoint that
# sends something to the customer in the name of a person: messages, Flows,
# payment requests, contact info requests, location and contact cards. Only
# the people who answer the conversation do it. The access token of an
# administrator (integrations such as n8n) is not held to it, and neither are
# agent bots (no Current.user).
module ReplyRuleGuard
  extend ActiveSupport::Concern

  private

  def ensure_reply_allowed!
    return if admin_access_token?

    refusal = Conversations::ReplyRule.new(conversation: @conversation, user: Current.user).refusal
    refuse_reply(refusal) if refusal
  end

  # What reaches the customer without being a reply (video call link, call
  # permission, reaction, follow-up started by hand): only "Conversa nova nasce
  # pendente" holds it, until a person takes the conversation.
  def ensure_taken!
    return if admin_access_token?

    refuse_reply(:pending) if Conversations::ReplyRule.new(conversation: @conversation, user: Current.user).waiting_to_be_taken?
  end

  # A colleague's conversation is concluded, snoozed and opened only by who answers it.
  def ensure_status_change_allowed!(status = params[:status])
    return if admin_access_token? || Conversations::ReplyRule.new(conversation: @conversation, user: Current.user).can_change_status?(status)

    refuse_reply(:status_refused)
  end

  def refuse_reply(refusal)
    render json: { error: I18n.t("conversations.reply_rule.#{refusal}", name: @conversation.assignee&.name.to_s), reason: refusal },
           status: :forbidden
  end

  def admin_access_token?
    authenticate_by_access_token? && Current.account_user&.administrator?
  end
end

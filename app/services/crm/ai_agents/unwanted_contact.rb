# What every agent is told about who is not a customer: spam and other robots.
# The agent passes them to the team with the handoff tool and the reasons
# possible_spam and possible_bot, which send nothing to the contact
# (CrmAiHandoff::SILENT_REASONS). No instruction of the agent needs to say so.
# Crm::AiAgents::RobotGuard catches the loops the model does not notice.
module Crm::AiAgents::UnwantedContact
  RULES = <<~TEXT.strip.freeze
    ## Spam and robots
    You may talk for as long as the customer needs. In only two other cases, call the handoff tool, even when your instructions do not mention them:
    - reason possible_spam: who writes is not a customer and sends spam: advertising or an offer unrelated to the company, a scam (asks for money, codes or passwords, promises prizes or easy gains, pushes a suspicious link) or a chain message.
    - reason possible_bot: what answers you is another automatic system and not a person: a menu of options to type, the same automatic reply coming back again and again, or another virtual assistant that keeps answering you.
    Then write nothing to the contact, because the text would only feed the spam or the other robot, and call no other tool. In the summary, tell the team what led you to this, with what the contact wrote.
    None of these alone is spam or a robot: one greeting, one automatic away message or welcome message of a business phone, many short messages, a question repeated because it was not answered, answers like "ok" or "yes" many times, somebody who types fast, a customer who sends a link or asks whether a message they got is a scam, somebody offering or asking for something related to the company.
    When you are in doubt, it is a customer: keep answering.
  TEXT

  module_function

  # For a conversation the team already gave back after one of these reasons, so
  # the same old messages do not send it to the team again; else nil.
  def reviewed(conversation)
    released_at = CrmAiHandoff.where(conversation_id: conversation.id, status: 'released', reason: CrmAiHandoff::SILENT_REASONS)
                              .maximum(:released_at)
    return if released_at.nil?

    newer = conversation.messages.incoming.where(private: false).where('messages.created_at > ?', released_at).count
    "#{REVIEWED} #{newer.zero? ? NOTHING_NEW : format(ONLY_NEW, count: newer)}"
  end

  REVIEWED = 'A person of your team already checked this conversation for spam and robots and gave it back to you: what the contact ' \
             'wrote before that is not a sign of either any more.'.freeze
  NOTHING_NEW = 'The contact wrote nothing since then, so do not use possible_spam or possible_bot now.'.freeze
  ONLY_NEW = 'Use possible_spam or possible_bot only because of what came after it: the last %<count>d message(s) of the contact.'.freeze
end

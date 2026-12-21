# How the AI writes to the customer from what a person of the team told it
# ("Devolver com orientação": a handoff, Crm::AiAgents::GuidedReply, or a case
# answer, Crm::SupportCases::CustomerMessage). The team text is a source of
# facts and orders, never the message itself: the AI writes the message again,
# in its own tone and for the channel, with the facts of the team text and of
# the knowledge base only.
module Crm::AiAgents::GuidanceWriting
  FACTS_RULE = 'Treat what your team wrote as notes for you, not as a message to copy: it gives you the facts and what to do. ' \
               'Use only its facts and those of your instructions, the company memory and the knowledge base. Pass on prices, ' \
               'deadlines, amounts, dates, links, phone numbers and other data exactly as written, without changing their meaning, ' \
               'and never add facts, prices, deadlines or links that are not there.'.freeze
  ORDERS_RULE = 'When it tells you what to do or to say (for example "diga que...", "não ofereça..."), do it, without quoting ' \
                'it. Never tell the customer that you received guidance, nor who wrote it.'.freeze
  WRITING_RULES = [
    'Write the message yourself, in your tone and following your instructions; never repeat the text of your team word for word.',
    'Go back to what the customer asked, in a natural way (for example "Sobre a sua pergunta dos benefícios, ..."), without ' \
    'greeting again.',
    'Write well: cordial, clear and organized, with correct spelling and punctuation. When there are several items, put them ' \
    'in a short list, one per line, and say in a few words what each one is when the knowledge base explains it.',
    'When something the customer needs to know is missing, ask the customer or say what you can confirm; never guess it.',
    'End by offering more help or by saying the next step.'
  ].freeze
  WHATSAPP_FORMAT = 'This is WhatsApp: plain text in short paragraphs; no headings, tables or Markdown links ([text](url)); bold ' \
                    'only with single asterisks (*text*) and rarely; lists with "•" at the start of the line; write links as they ' \
                    'are.'.freeze
  PLAIN_FORMAT = 'Plain text in short paragraphs; no headings or tables; lists with "-" at the start of the line; write links ' \
                 'as they are.'.freeze

  # The rules for the message written right after the guidance, as one block.
  def self.rules(conversation)
    [FACTS_RULE, ORDERS_RULE, *WRITING_RULES, format_rule(conversation)].map { |rule| "- #{rule}" }.join("\n")
  end

  def self.format_rule(conversation)
    inbox = conversation.inbox
    inbox&.whatsapp? || inbox&.twilio_whatsapp? ? WHATSAPP_FORMAT : PLAIN_FORMAT
  end
end

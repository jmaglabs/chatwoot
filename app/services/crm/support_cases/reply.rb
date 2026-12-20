# What a person decided about a case (see Crm::SupportCases). Everything is
# decided under the case lock, so a double click or a repeated request
# (same request_token) changes the case, and reaches the customer, only once.
#
# Raises Refused, with a code and a text for the person, when the case cannot
# take this answer now (already closed, message on its way, a person has the
# conversation, WhatsApp window closed...). Nothing is saved then.
#
# guidance: true ("Devolver à IA com orientação" in the Central de alertas): the
# answer done is also kept as guidance for the AI in the conversation (private
# note, later answers read it) and, with save_to_knowledge, suggested for the
# knowledge base (Crm::AiAgents::Guidance). The AI message itself is the one of
# the case (Crm::SupportCases::CustomerMessage). guidance_result: what it did.
class Crm::SupportCases::Reply
  class Refused < StandardError
    attr_reader :code

    def initialize(code)
      @code = code
      text = I18n.t("crm_support_cases.refused.#{code}", default: nil, min: Crm::AiAgents::Guidance::MIN_TEXT)
      super(text || Crm::SupportCases.reason_text(code))
    end
  end

  TELLS_CUSTOMER = [SupportCaseEvent::DONE, SupportCaseEvent::ASK_CUSTOMER].freeze

  attr_reader :guidance_result

  # options: request_token:, guidance:, save_to_knowledge:
  def initialize(support_case:, user:, outcome:, content:, **options)
    @case = support_case
    @user = user
    @outcome = outcome.to_s
    @content = content.to_s.strip
    @request_token = options[:request_token].to_s.strip.first(64).presence
    @guidance = ActiveModel::Type::Boolean.new.cast(options[:guidance]) && @outcome == SupportCaseEvent::DONE
    @save_to_knowledge = options[:save_to_knowledge]
  end

  def perform
    @case.with_lock { decide unless repeated? }
    Crm::SupportCases::ReplyJob.perform_later(@event.id) if @event&.pending?
    @case
  end

  private

  def decide
    check!
    @event = @case.events.create!(kind: @outcome, content: @content, user: @user, request_token: @request_token,
                                  delivery_status: ('pending' if tells_customer?))
    tells_customer? ? wait_delivery : finish
    hand_over if @event.escalation?
    keep_guidance if @guidance
  end

  def tells_customer?
    TELLS_CUSTOMER.include?(@outcome)
  end

  def repeated?
    @request_token.present? && @case.events.exists?(request_token: @request_token)
  end

  def check!
    reason = answer_problem || case_problem
    reason ||= Crm::SupportCases.delivery_block(@case.conversation) if tells_customer?
    raise Refused, reason if reason
  end

  def answer_problem
    return 'outcome_invalid' unless SupportCaseEvent::OUTCOMES.include?(@outcome)
    return 'content_blank' if @content.blank?
    return 'content_short' if @guidance && @content.length < Crm::AiAgents::Guidance::MIN_TEXT

    'content_long' if @content.length > 4000
  end

  def case_problem
    return 'resolved' if @case.resolved_at?
    return 'pilot' if @case.pilot?
    return 'waiting_delivery' if @case.waiting_on == SupportCase::WAITING_DELIVERY

    'waiting_customer' if tells_customer? && @case.waiting_on == SupportCase::WAITING_CUSTOMER
  end

  def keep_guidance
    @guidance_result = Crm::AiAgents::Guidance.new(conversation: @case.conversation, user: @user, text: @content,
                                                   save_to_knowledge: @save_to_knowledge).perform(answer: false)
  end

  # Who answers a case nobody took becomes the person on it.
  def taken_by
    @case.acknowledged_at? ? {} : { acknowledged_by: @user, acknowledged_at: Time.current }
  end

  def wait_delivery
    @case.update!(waiting_on: SupportCase::WAITING_DELIVERY, attention: nil, **taken_by)
  end

  def finish
    @case.update!(outcome: @outcome, resolution: @content, resolved_at: Time.current, resolved_by: @user,
                  waiting_on: nil, attention: nil, **taken_by)
  end

  # People take the conversation: the AI stops there, the handoff shows up in
  # the Central de alertas and the agent handoff message goes to the customer.
  def hand_over
    conversation = @case.conversation
    agent = CrmAiAgent.for_conversation(conversation)
    handoff = Crm::AiAgents::Handoff.new(agent: agent, conversation: conversation, reason: 'case_escalated',
                                         summary: "#{@case.title}\n\n#{@content}",
                                         pending_question: Crm::AiAgents::PendingQuestion.for_case(@case)).perform
    return if handoff.nil? || agent&.handoff_message.blank?

    @event.update!(customer_text: agent.handoff_message, delivery_status: 'pending')
  end
end

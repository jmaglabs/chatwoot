# What an AI agent may do in its conversation besides answering, each behind a
# capability chosen per agent (all off by default, only handoff is fixed):
# - move_card: move the conversation card to a stage of a funnel linked to the
#   inbox (or of a funnel where the conversation already has a card), creating
#   the card when the conversation has none in that funnel;
# - open_case: open a support case, at most one open case per conversation,
#   also for what the AI must confirm with the team before answering; while the
#   case is open, add_to_case writes in it what the customer asks or tells anew.
#   When the team asked the customer something in a case, any agent gets the
#   tool that gives the answer back (Crm::SupportCases), with no capability;
# - schedule_followup: start an active follow-up or stop a running one;
# - create_reminder and add_label: see Crm::AiAgents::TeamActions.
#
# The tools only acknowledge during the model call. This class lists the
# choices in the prompt, then re-checks every call and applies it after the
# answer was accounted and outside the conversation lock, as the agent bot
# (Current.executed_by). Every call, done or refused, becomes one line of a
# single private note, so the team sees what the AI did; done actions are also
# recorded for the AI report (CrmAiActionEvent).
class Crm::AiAgents::Actions # rubocop:disable Metrics/ClassLength
  include Crm::AiAgents::TeamActions

  MAX_CALLS = 5
  MAX_FUNNELS = 10
  MAX_STAGES_PER_FUNNEL = 15
  MAX_FLOWS = 20
  TOOLS = {
    'move_card' => Crm::AiAgents::MoveCardTool,
    'open_case' => Crm::AiAgents::OpenCaseTool,
    'schedule_followup' => [Crm::AiAgents::StartFollowupTool, Crm::AiAgents::CancelFollowupTool],
    'create_reminder' => Crm::AiAgents::CreateReminderTool,
    'add_label' => Crm::AiAgents::AddLabelTool
  }.freeze
  # The method that runs each tool.
  HANDLERS = { 'move_card' => :move_card, 'open_case' => :open_case, 'add_to_case' => :add_to_case,
               'provide_case_answer' => :answer_case,
               'start_followup' => :start_followup, 'cancel_followup' => :cancel_followup,
               'create_reminder' => :create_reminder, 'add_label' => :add_label }.freeze
  CASE_TITLE_MAX = 160
  CASE_DETAILS_MAX = 4_000
  FOLLOWUP_START_REASON = 'ai_agent'.freeze
  FOLLOWUP_CANCEL_REASON = 'cancelled_by_ai'.freeze
  # A capability whose module is off for the account is left out of the tools and the prompt (the others need none).
  CAPABILITY_MODULES = { 'move_card' => 'crm_funnels', 'open_case' => 'support_cases', 'schedule_followup' => 'crm_followups' }.freeze

  # What each applied call did, for the runs screen: { action:, result:, detail: }.
  # Only codes and names of stages and follow-ups, never the case text.
  attr_reader :results

  def initialize(agent:, conversation:)
    @agent = agent
    @conversation = conversation
    @results = []
  end

  def tools
    list = TOOLS.flat_map { |capability, tools| offered?(capability) ? Array(tools) : [] }
    list << Crm::AiAgents::CaseNoteTool if note_case
    waiting_case ? list + [Crm::AiAgents::CaseAnswerTool] : list
  end

  # The agent sends to the team, in a case, what it would otherwise check with it.
  def case_tool?
    capability?('open_case')
  end

  def tool_names
    tools.map(&:tool_name)
  end

  # The tool that takes a question to the team now (Crm::AiAgents::HandoffChoice):
  # add_to_case while a case takes notes, open_case when none is open, else nil.
  def case_tool_for_question
    names = tool_names
    return Crm::AiAgents::CaseNoteTool.tool_name if names.include?(Crm::AiAgents::CaseNoteTool.tool_name)

    Crm::AiAgents::OpenCaseTool.tool_name if names.include?(Crm::AiAgents::OpenCaseTool.tool_name) && open_case_record.nil?
  end

  # Prompt text with the ids the model may use, or nil without action tools.
  def prompt_section
    parts = [move_card_section, open_case_section, waiting_case_section, followups_section, reminder_section, label_section].compact
    return if parts.empty?

    "## Actions you can take\nUse these tools only when the conversation clearly calls for it, and still answer " \
      "the customer normally. Do not mention internal cards, cases, follow-ups, reminders or labels to the customer.\n\n#{parts.join("\n\n")}"
  end

  # Applies the action calls of a model result. Returns the note lines.
  def apply(tool_calls)
    lines = []
    as_agent do
      requested(tool_calls).each do |call|
        result = run(call[:name].to_s, call[:arguments].to_h.stringify_keys)
        lines << result if result
      end
    end
    lines
  ensure
    # Also on an unexpected error: what was already done stays on record.
    add_note(lines) if lines.present?
  end

  private

  def capability?(name)
    return false unless @agent.capability?(name)

    CAPABILITY_MODULES.key?(name) ? AccountModules.enabled?(@conversation.account, CAPABILITY_MODULES[name]) : true
  end

  # A reminder needs a person to remind.
  def offered?(capability)
    capability?(capability) && (capability != 'create_reminder' || reminder_person.present?)
  end

  def requested(tool_calls)
    Array(tool_calls).select { |call| tool_names.include?(call[:name].to_s) }
                     .uniq { |call| [call[:name].to_s, call[:arguments].to_h.stringify_keys] }
                     .first(MAX_CALLS)
  end

  def run(name, arguments)
    @running = name
    handler = HANDLERS[name]
    send(handler, arguments) if handler
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique => e
    Rails.logger.warn("[CRM AI agents] #{name} refused for conversation #{@conversation.id}: #{e.class}")
    line(:failed, action: name)
  end

  # --- move_card ---

  def move_card(arguments)
    stage = movable_stages.find { |item| item.id == integer(arguments['stage_id']) }
    return line(:stage_unavailable) if stage.nil?

    task = stage.funnel.tasks.find_by(conversation_id: @conversation.id)
    return line(:card_closed, stage: stage_label(stage)) if task && !task.open?
    return if task&.stage_id == stage.id

    place_card(task, stage)
  end

  def place_card(task, stage)
    task ||= stage.funnel.tasks.new(account_id: @conversation.account_id, conversation: @conversation,
                                    title: Crm::Funnels::TaskTitle.for(@conversation))
    task.place!(stage, 0)
    track('move_card')
    line(:card_moved, stage: stage_label(stage))
  end

  # Funnels where the conversation already has a card come first, so the
  # limit never hides them; then the funnels linked to the inbox.
  def movable_funnels
    @movable_funnels ||= begin
      scope = CrmFunnel.where(account_id: @conversation.account_id).includes(:stages).order(:id)
      with_card = scope.where(id: CrmTask.where(conversation_id: @conversation.id).select(:funnel_id)).limit(MAX_FUNNELS).to_a
      linked = scope.where(id: CrmFunnelInbox.where(inbox_id: @conversation.inbox_id).select(:funnel_id))
                    .where.not(id: with_card.map(&:id)).limit(MAX_FUNNELS).to_a
      (with_card + linked).first(MAX_FUNNELS)
    end
  end

  def movable_stages
    movable_funnels.flat_map { |funnel| funnel.stages.first(MAX_STAGES_PER_FUNNEL) }
  end

  def move_card_section
    return unless capability?('move_card')

    stages = movable_stages
    return "### Funnel stages (move_card)\nNo funnel is linked to this inbox: do not call move_card." if stages.empty?

    "### Funnel stages (move_card)\n#{current_cards_line}\n#{stages.map { |stage| stage_line(stage) }.join("\n")}"
  end

  def current_cards_line
    cards = CrmTask.where(conversation_id: @conversation.id, funnel_id: movable_funnels.map(&:id)).includes(:funnel, :stage)
    return 'This conversation has no card yet; move_card creates it.' if cards.empty?

    "Current cards: #{cards.map { |card| "#{stage_label(card.stage)}#{' (closed)' unless card.open?}" }.join('; ')}."
  end

  def stage_line(stage)
    details = [stage.meaning && "meaning: #{stage.meaning}", stage.closing? && "closes the card as #{stage.kind}",
               stage.ai_description.presence].select(&:present?)
    "- stage id #{stage.id}: #{stage_label(stage)}#{" (#{details.join('; ')})" if details.any?}"
  end

  def stage_label(stage)
    "#{stage.funnel.name} > #{stage.name}"
  end

  # --- open_case ---

  def open_case(arguments)
    title = arguments['title'].to_s.squish.truncate(CASE_TITLE_MAX)
    details = arguments['details'].to_s.strip.truncate(CASE_DETAILS_MAX)
    return line(:case_blank) if title.blank? || details.blank?
    return line(:case_already_open) if open_case_record

    SupportCase.create!(conversation: @conversation, crm_ai_agent: @agent, title: title, details: details,
                        pending_question: Crm::AiAgents::PendingQuestion.clean(arguments['question']))
    track('open_case')
    line(:case_opened, title: title)
  end

  def open_case_record
    SupportCase.open.where(conversation_id: @conversation.id).order(:id).first
  end

  def open_case_section
    return unless capability?('open_case')

    existing = open_case_record
    if existing.nil?
      return "### Support case (open_case)\nNo case is open for this conversation. Whenever the team must answer or act, or you " \
             'would say that you will check, confirm or ask the team and come back, call open_case in this same turn: never ' \
             'promise to check without it. Then tell the customer, in one short sentence, that you will confirm it and get back ' \
             'soon, without mentioning a person, an attendant, the team or a specialist. Never promise a deadline and never ' \
             'guess the answer.'
    end
    return case_on_its_way_section(existing) if existing.waiting_on == SupportCase::WAITING_DELIVERY

    "### Support case (open_case, add_to_case)\nA case is already open (\"#{existing.title}\"): do not call open_case. When the " \
      'customer asks for something new or gives new facts the team must know (anything you would check with the team), ' \
      'call add_to_case with it and tell the customer that you will confirm that too and get back, without a deadline and ' \
      'without mentioning the team. If the customer only asks how it is going, say you are still confirming it. Never ' \
      'answer for the team.'
  end

  def case_on_its_way_section(existing)
    "### Support case (open_case)\nA case is open (\"#{existing.title}\") and the team answer is on its way to the customer: " \
      'do not call open_case. If the customer asks about it, say you are still confirming it and will get back soon.'
  end

  # --- add_to_case ---

  def add_to_case(arguments)
    note = arguments['note'].to_s.strip.truncate(CASE_DETAILS_MAX)
    return line(:case_note_blank) if note.blank?
    return line(:case_note_unavailable) if note_case.nil? || !Crm::SupportCases.customer_added!(note_case, note)

    line(:case_note_added, title: note_case.title)
  end

  # The open case the AI may write in: not while the answer is on its way.
  def note_case
    return @note_case if defined?(@note_case)

    existing = open_case_record if capability?('open_case')
    @note_case = existing if existing && existing.waiting_on != SupportCase::WAITING_DELIVERY
  end

  # --- provide_case_answer ---

  def answer_case(arguments)
    return line(:case_answer_unavailable) if waiting_case.nil? || waiting_case.id != integer(arguments['case_id'])
    return line(:case_answer_blank) if arguments['answer'].to_s.strip.blank?
    return line(:case_answer_unavailable) unless Crm::SupportCases.customer_answered!(waiting_case, arguments['answer'])

    line(:case_answered, title: waiting_case.title)
  end

  # The case where the team asked the customer something (any agent may answer).
  def waiting_case
    return @waiting_case if defined?(@waiting_case)

    @waiting_case = if AccountModules.enabled?(@conversation.account, 'support_cases')
                      SupportCase.open.where(conversation_id: @conversation.id, waiting_on: SupportCase::WAITING_CUSTOMER).order(:id).first
                    end
  end

  def waiting_case_section
    return if waiting_case.nil?

    question = waiting_case.events.where(kind: SupportCaseEvent::ASK_CUSTOMER).last
    "### Information the team needs (provide_case_answer)\nCase id #{waiting_case.id} (\"#{waiting_case.title}\") waits for the " \
      "customer. You asked: \"#{(question&.customer_text.presence || question&.content).to_s.squish.truncate(600)}\". As soon as the " \
      'customer gives it, call provide_case_answer with this case id.'
  end

  # --- schedule_followup ---

  def start_followup(arguments)
    flow = active_flows.find { |item| item.id == integer(arguments['flow_id']) }
    return line(:followup_unavailable) if flow.nil?

    run = Crm::Followups::Starter.start(flow: flow, conversation: @conversation, reason: FOLLOWUP_START_REASON)
    return line(:followup_already_running, flow: flow.name) unless run

    track('start_followup')
    line(:followup_started, flow: flow.name)
  end

  def cancel_followup(arguments)
    runs = running_runs.where(flow_id: integer(arguments['flow_id'])).includes(:flow).to_a
    return line(:followup_not_running) if runs.empty?

    runs.each { |run| Crm::Followups::Runner.new(run).cancel!(FOLLOWUP_CANCEL_REASON) }
    track('cancel_followup')
    line(:followup_cancelled, flow: runs.first.flow.name)
  end

  def active_flows
    @active_flows ||= CrmFollowupFlow.where(account_id: @conversation.account_id).active.order(:name, :id).limit(MAX_FLOWS).to_a
  end

  def running_runs
    CrmFollowupRun.active.where(account_id: @conversation.account_id, conversation_id: @conversation.id)
  end

  def followups_section
    return unless capability?('schedule_followup')

    flows = active_flows
    return "### Follow-ups (start_followup, cancel_followup)\nNo follow-up is on: do not call these tools." if flows.empty?

    running = running_runs.distinct.pluck(:flow_id)
    lines = flows.map do |flow|
      "- follow-up id #{flow.id}: #{flow.name}#{" (#{flow.description.squish.truncate(200)})" if flow.description.present?}" \
        "#{' [running in this conversation]' if running.include?(flow.id)}"
    end
    "### Follow-ups (start_followup, cancel_followup)\n#{lines.join("\n")}"
  end

  # --- report ---

  # Done actions feed the AI report (CrmAiActionEvent); refused ones do not.
  def track(action)
    CrmAiActionEvent.record(agent: @agent, conversation: @conversation, action: action)
  end

  # --- note ---

  def line(key, **values)
    @results << { action: @running, result: key.to_s, detail: values[:stage] || values[:flow] || values[:label] }.compact
    with_account_locale { I18n.t("crm_ai_agents.actions.#{key}", **values) }
  end

  def add_note(lines)
    content = with_account_locale { I18n.t('crm_ai_agents.actions.note', agent: @agent.name) }
    Messages::MessageBuilder.new(@agent.agent_bot, @conversation,
                                 { content: "#{content}\n#{lines.map { |item| "- #{item}" }.join("\n")}",
                                   private: true, message_type: :outgoing, machine_written: true }).perform
  end

  def with_account_locale(&)
    locale = @conversation.account.locale.to_s
    I18n.with_locale(I18n.locale_available?(locale) ? locale : I18n.default_locale, &)
  end

  def integer(value)
    value.to_s.strip.match?(/\A\d+\z/) ? value.to_s.strip.to_i : nil
  end

  def as_agent
    previous_executor = Current.executed_by
    previous_user = Current.user
    Current.executed_by = @agent.agent_bot
    Current.user = nil
    yield
  ensure
    Current.executed_by = previous_executor
    Current.user = previous_user
  end
end

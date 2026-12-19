# What the engine does in the test of the editor: nothing leaves the screen.
# Messages, fields and labels stay in `memory`, which goes back to the editor
# and returns with the next answer typed in the test.
class Crm::Chatbots::TestWorld
  attr_reader :account, :now, :messages, :notes, :memory

  # memory: { 'chatbot_id' => id of the flow in use, 'fields' => {}, 'labels' => [] }
  def initialize(account:, memory:, flows: {}, now: Time.current)
    @account = account
    @now = now
    @memory = { 'fields' => {}, 'labels' => [] }.merge(memory.slice('chatbot_id', 'fields', 'labels'))
    @flows = flows
    @messages = []
    @notes = []
  end

  # The test shows the file by its name; the WhatsApp template never shows up
  # (the window of the test is always open).
  def say(text, options: nil, media: nil, template: nil) # rubocop:disable Lint/UnusedMethodArgument
    content = render(text)
    file = media.is_a?(Hash) ? media.slice('name', 'file_type').presence : nil
    return if content.blank? && file.nil?

    @messages << { text: content.presence, options: options, media: file }.compact
    @messages.size
  end

  def reached?(_outbound_id)
    true
  end

  def rule?(rule)
    Crm::Chatbots::TestRules.new(labels: @memory['labels'], fields: @memory['fields']).met?(rule)
  end

  def act(action)
    case action['type']
    when 'add_label' then change_labels(action['label'], add: true)
    when 'remove_label' then change_labels(action['label'], add: false)
    when 'set_field' then save_field(action['field'], action['value'].is_a?(String) ? render(action['value']) : action['value'])
    else note_record(action)
    end
  end

  def save_field(field, value)
    @memory['fields'] = @memory['fields'].merge(field => value)
    note(:field, field: field, value: value)
    true
  end

  # In the test a keyword does not call another chatbot.
  def chatbot_for(_texts)
    nil
  end

  # The test goes on with what is on the editor of the other chatbot.
  def open_chatbot(chatbot_id)
    chatbot = CrmChatbot.find_by(id: chatbot_id, account_id: @account.id)
    return if chatbot.nil?

    @memory['chatbot_id'] = chatbot.id
    note(:chatbot, name: chatbot.name)
    @flows[chatbot.id] || Crm::Chatbots::Flow.new(chatbot.current_flow)
  end

  def default_error(block)
    I18n.t("crm_chatbots.not_understood.#{block['type'] == 'menu' ? 'menu' : block['answer_type']}")
  end

  private

  # A variable without a value in the test stays as it is, so the person sees
  # where the data of the customer goes.
  def render(text)
    text.to_s.gsub(Crm::Followups::StepsValidator::VARIABLE_PATTERN) do |variable|
      value(Regexp.last_match(1)).presence || variable
    end.strip
  end

  def value(name)
    return @memory['fields']['contact.name'].to_s.split(/\s+/).first if name == 'contact.first_name'

    @memory['fields'][name].to_s
  end

  def change_labels(label, add:)
    labels = @memory['labels']
    @memory['labels'] = add ? (labels | [label]) : (labels - [label])
    note(add ? :label_added : :label_removed, label: label)
  end

  # Stage, team and follow-up only show up as notes: nothing changes.
  def note_record(action)
    case action['type']
    when 'move_stage' then note(:move_stage, stage: stage_name(action))
    when 'set_team' then note(:team, team: record_name(Team, action['team_id']))
    when 'start_followup' then note(:followup, name: record_name(CrmFollowupFlow, action['followup_id']))
    end
  end

  def stage_name(action)
    CrmFunnelStage.joins(:funnel).where(crm_funnels: { account_id: @account.id }).find_by(id: action['stage_id'])&.name.to_s
  end

  def record_name(model, id)
    model.where(account_id: @account.id).find_by(id: id)&.name.to_s
  end

  def note(key, **)
    @notes << I18n.t("crm_chatbots.test.notes.#{key}", **)
  end
end

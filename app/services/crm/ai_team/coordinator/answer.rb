# The answer of the AI to the general agent: a text and, maybe, tasks for
# agents of the team.
module Crm::AiTeam::Coordinator::Answer
  REPLY_LENGTH = 4_000

  Data = Struct.new(:text, :tasks, keyword_init: true)

  module_function

  # nil when there is nothing usable. A plain text answer stands without tasks.
  def parse(content, agents)
    content = content.to_s.strip
    data = json_of(content)
    return plain(content) unless data

    tasks = tasks_of(data['tasks'], agents.index_by(&:id))
    text = data['reply'].to_s.strip.first(REPLY_LENGTH)
    Data.new(text: text, tasks: tasks) if text.present? || tasks.any?
  end

  def json_of(content)
    json = content[/\{.*\}/m]
    data = json && JSON.parse(json)
    data if data.is_a?(Hash) && (data.key?('reply') || data.key?('tasks'))
  rescue JSON::ParserError
    nil
  end

  # A cut or broken JSON is no answer.
  def plain(content)
    return if content.blank? || content.start_with?('{', '```')

    Data.new(text: content.first(REPLY_LENGTH), tasks: [])
  end

  def tasks_of(list, agents)
    return [] unless list.is_a?(Array)

    list.filter_map { |item| task_of(item, agents) }.first(Crm::AiTeam::Coordinator::Context::MAX_TASKS)
  end

  def task_of(item, agents)
    return unless item.is_a?(Hash)

    agent = agents[item['agent_id'].to_i]
    title = item['title'].to_s.squish.truncate(CrmAiDelivery::TITLE_LENGTH)
    request = item['request'].to_s.strip.truncate(CrmAiDelivery::REQUEST_LENGTH)
    return if agent.nil? || title.blank? || request.blank?

    { 'agent_id' => agent.id, 'agent_name' => agent.name, 'title' => title, 'request' => request }
  end
end

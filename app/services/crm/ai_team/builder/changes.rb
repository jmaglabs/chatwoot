# The fields of a proposal of the Criador de agentes as the Central shows them:
# each with its name, the value before and after in words, and, for the
# instructions, the lines removed and added.
#
#   Crm::AiTeam::Builder::Changes.new(account, before, after).items
#   # => [{ 'field' => 'instructions', 'label' => 'Instruções', 'before' => '...', 'after' => '...',
#   #       'lines' => [{ 'op' => 'removed', 'text' => '...' }, ...] }]
class Crm::AiTeam::Builder::Changes
  # knowledge_scope shows the chosen articles (knowledge_item_ids) too.
  ORDER = %w[name instructions routing_description handoff_message handoff_team_id capabilities knowledge_scope provider model
             schedule out_of_hours_message].freeze
  # Past this many lines on both sides the instructions show whole, before and after.
  MAX_DIFF_CELLS = 250_000
  WEEKDAYS = %w[sun mon tue wed thu fri sat].freeze

  # before: nil for a new agent.
  def initialize(account, before, after)
    @account = account
    @before = before&.to_h&.stringify_keys
    # A change names only the fields it changes: the rest stays as before.
    @after = (@before || {}).merge(after.to_h.stringify_keys)
  end

  def items
    ORDER.filter_map do |field|
      before = @before && text(field, @before)
      after = text(field, @after)
      next if @before && before == after
      next if @before.nil? && after.blank?

      item = { 'field' => field, 'label' => t("fields.#{field}"), 'before' => before, 'after' => after }.compact
      item['lines'] = lines(before.to_s, after.to_s) if field == 'instructions' && @before
      item
    end
  end

  private

  def text(field, config)
    value = config[field]
    case field
    when 'capabilities' then capabilities(value)
    when 'knowledge_scope' then knowledge(config)
    when 'schedule' then schedule(value)
    when 'handoff_team_id' then value.present? ? Team.where(account_id: @account.id, id: value).pick(:name).to_s : nil
    else value.to_s.presence
    end
  end

  def capabilities(value)
    Array(value).map(&:to_s).sort_by { |name| CrmAiAgent::CAPABILITIES.index(name) || 99 }
                .map { |name| t("capabilities.#{name}", default: name) }.join(', ').presence
  end

  def knowledge(config)
    return t('knowledge_all') unless config['knowledge_scope'].to_s == 'selected'

    titles = CrmKnowledgeItem.where(account_id: @account.id, id: Array(config['knowledge_item_ids'])).order(:id).pluck(:title)
    t('knowledge_selected', list: titles.join(', '))
  end

  def schedule(value)
    days = Crm::AiAgents::Schedule.normalize(value)
    return t('always') unless days && Crm::AiAgents::Schedule.valid?(days)

    days.each_with_index.map do |day, index|
      name = t("weekdays.#{WEEKDAYS[index]}")
      day ? "#{name} #{day['start']}–#{day['end']}" : "#{name} #{t('closed')}"
    end.join(' · ')
  end

  # The lines of the instructions, kept, removed and added, in order (longest common subsequence).
  def lines(before, after)
    old = before.split("\n")
    new = after.split("\n")
    return whole(old, new) if old.size * new.size > MAX_DIFF_CELLS

    walk(old, new, common_lengths(old, new))
  end

  def whole(old, new)
    old.map { |line| { 'op' => 'removed', 'text' => line } } + new.map { |line| { 'op' => 'added', 'text' => line } }
  end

  def common_lengths(old, new)
    table = Array.new(old.size + 1) { Array.new(new.size + 1, 0) }
    (old.size - 1).downto(0) do |i|
      (new.size - 1).downto(0) do |j|
        table[i][j] = old[i] == new[j] ? table[i + 1][j + 1] + 1 : [table[i + 1][j], table[i][j + 1]].max
      end
    end
    table
  end

  def walk(old, new, table)
    result = []
    i = j = 0
    while i < old.size || j < new.size
      if i < old.size && j < new.size && old[i] == new[j]
        result << { 'op' => 'same', 'text' => old[i] }
        i += 1
        j += 1
      elsif i < old.size && (j >= new.size || table[i + 1][j] >= table[i][j + 1])
        result << { 'op' => 'removed', 'text' => old[i] }
        i += 1
      else
        result << { 'op' => 'added', 'text' => new[j] }
        j += 1
      end
    end
    result
  end

  def t(key, **)
    I18n.t("crm_ai_team.builder.#{key}", **)
  end
end

# The texts of the answers of the Criador de agentes: the proposal of a new
# AI agent and the changes of one that exists, in readable lines.
#
#   text = Crm::AiTeam::Builder::Text.new(context)
#   text.create(data, proposal, inbox_ids, items)
#   text.adjust(change, closing)
class Crm::AiTeam::Builder::Text
  SHOWN_TEXT = 280
  SUMMARY = 400

  def initialize(context)
    @context = context
  end

  def create(data, proposal, inbox_ids, items)
    lines = [t('create.title', name: safe(proposal.config['name'])), summary(data)]
    lines << items.map { |item| "- **#{item['label']}**: #{safe(short(item['after']))}" }.join("\n")
    lines << inboxes(inbox_ids) << dropped(proposal) << t('create.rules')
    lines.compact_blank.join("\n\n")
  end

  # change: Crm::AiTeam::Agents::Builder::Change (target, data, proposal, items).
  def adjust(change, closing)
    lines = [t('adjust.title', name: safe(change.target.name)), summary(change.data)]
    lines << change.items.map { |item| "- **#{item['label']}**: #{change_line(item)}" }.join("\n")
    lines << t('adjust.over_draft') if @context.draft?
    lines << dropped(change.proposal) << closing
    lines.compact_blank.join("\n\n")
  end

  # Names and texts come from the AI and from people: never let them become links or formatting.
  def safe(text)
    text.to_s.gsub(/[\\`*_\[\]<>|#]/) { |char| "\\#{char}" }
  end

  private

  def summary(data)
    safe(data['summary'].to_s.squish.first(SUMMARY)) if data['summary'].present?
  end

  def inboxes(inbox_ids)
    names = @context.inbox_names(inbox_ids)
    t('create.inboxes', list: names.map { |name| safe(name) }.join(', ')) if names.any?
  end

  def dropped(proposal)
    return if proposal.dropped.empty?

    fields = proposal.dropped.map { |field| field.start_with?('knowledge') ? 'knowledge_scope' : field }.uniq
    t('dropped', list: fields.map { |field| t("fields.#{field}", default: field) }.join(', '))
  end

  def change_line(item)
    return t('adjust.instructions_changed', added: count(item, 'added'), removed: count(item, 'removed')) if item['lines']

    "#{shown(item['before'])} → #{shown(item['after'])}"
  end

  def shown(value)
    safe(short(value.presence || t('empty')))
  end

  def count(item, kind)
    item['lines'].count { |line| line['op'] == kind }
  end

  def short(text)
    text.to_s.squish.truncate(SHOWN_TEXT)
  end

  def t(key, **)
    I18n.t("crm_ai_team.builder.#{key}", **)
  end
end

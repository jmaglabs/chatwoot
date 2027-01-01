# The tools of other systems a CrmAiAgent may call (CrmAiTool), chosen in its
# "Ferramentas": tool_choices is [{ 'tool_id' => 1, 'mode' => 'read' }], sorted by tool.
#
# read: it only looks something up. action: it may also do something in the other
# system, after the customer confirms (Crm::AiTools::Toolbox).
module CrmAiAgentTools
  extend ActiveSupport::Concern

  TOOL_MODES = %w[read action].freeze
  MAX_TOOLS = 10

  included do
    validate :tool_choices_in_account, if: :will_save_change_to_tool_choices?

    before_validation { self.tool_choices = self.class.normalized_tool_choices(tool_choices) }
  end

  class_methods do
    def normalized_tool_choices(value)
      choices = Array(value).filter_map do |choice|
        choice = (choice.respond_to?(:to_unsafe_h) ? choice.to_unsafe_h : choice.to_h).stringify_keys
        id = choice['tool_id'].to_s.strip
        { 'tool_id' => id.to_i, 'mode' => choice['mode'].to_s.strip.presence || 'read' } if id.match?(/\A\d+\z/)
      end
      choices.uniq { |choice| choice['tool_id'] }.sort_by { |choice| choice['tool_id'] }
    end

    # The choices whose tool still exists in the account (drafts and versions read later).
    def existing_tool_choices(account_id, value)
      choices = normalized_tool_choices(value)
      existing = CrmAiTool.where(account_id: account_id, id: choices.pluck('tool_id')).ids
      choices.select { |choice| existing.include?(choice['tool_id']) }
    end
  end

  # Whether some chosen tool may change something in another system: one chosen as
  # action, or a server MCP with a tool it does not mark read only (that one is an
  # action in any mode, Crm::AiTools::Toolbox).
  def acts_on_other_systems?
    return true if tool_choices.any? { |choice| choice['mode'] == 'action' }
    return false if tool_choices.empty?

    CrmAiTool.where(account_id: account_id, id: tool_choices.pluck('tool_id'))
             .any? { |tool| tool.mcp? && tool.mcp_tools.any? { |entry| entry['read_only'] != true } }
  end

  private

  def tool_choices_in_account
    return errors.add(:tool_choices, self.class.error_text(:tools_too_many)) if tool_choices.size > MAX_TOOLS
    return errors.add(:tool_choices, self.class.error_text(:tool_mode_invalid)) if tool_choices.any? { |choice| TOOL_MODES.exclude?(choice['mode']) }

    ids = tool_choices.pluck('tool_id')
    errors.add(:tool_choices, self.class.error_text(:tool_invalid)) if CrmAiTool.where(account_id: account_id, id: ids).count != ids.size
  end
end

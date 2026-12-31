# The comment agent of an account (the Relacionamento of the Equipe de IA): how the AI writes the public replies of
# "Responder todos com IA" in the page "Comentários". It uses the main AI of the account
# (Configurações > IA > Geral), with its reserves. Born off.
class InstagramCommentAgent < ApplicationRecord
  # What a person may choose to keep for the team. Spam, offense and delicate subjects always stay
  # (Instagram::Comments::AgentReply).
  TEAM_TOPICS = %w[complaint price].freeze
  MAX_INSTRUCTIONS = 4_000
  KNOWLEDGE_SCOPES = %w[all selected].freeze

  logs_activity ignore: %i[knowledge_item_ids knowledge_file_ids]

  belongs_to :account

  before_validation :normalize

  validates :account_id, uniqueness: true
  validates :knowledge_scope, inclusion: { in: KNOWLEDGE_SCOPES }
  validate :instructions_fit
  validate :knowledge_choice_in_base, if: :knowledge_choice_changed?

  def self.for(account)
    find_or_initialize_by(account_id: account.id)
  end

  # An article or file that was deleted leaves the choices. An agent left with nothing stays
  # without a base: it never starts reading all of it.
  def self.forget_knowledge(account_id, column, id)
    column = connection.quote_column_name(column)
    where(account_id: account_id).where("#{column} @> ARRAY[?]::bigint[]", id)
                                 .update_all(["#{column} = array_remove(#{column}, ?)", id]) # rubocop:disable Rails/SkipsModelValidations
  end

  # The new version of an article takes the place of the old one.
  def self.replace_knowledge_item(account_id, old_id, new_id)
    where(account_id: account_id).where('knowledge_item_ids @> ARRAY[?]::bigint[]', old_id)
                                 .update_all(['knowledge_item_ids = array_append(array_remove(knowledge_item_ids, ?), ?)', old_id, new_id]) # rubocop:disable Rails/SkipsModelValidations
  end

  # A file that became articles. `agents` had chosen it before it was erased.
  def self.replace_knowledge_file(agents, _file_id, item_ids)
    where(id: agents.map(&:id)).find_each do |agent|
      agent.update_columns(knowledge_item_ids: (agent.knowledge_item_ids | item_ids).sort) # rubocop:disable Rails/SkipsModelValidations
    end
  end

  def whole_base?
    knowledge_scope != 'selected'
  end

  private

  def normalize
    self.instructions = instructions.to_s.strip.presence
    self.team_topics = TEAM_TOPICS & Array(team_topics).map(&:to_s)
    self.knowledge_scope = knowledge_scope.to_s.strip.presence || 'all'
    self.knowledge_item_ids = chosen(knowledge_item_ids)
    self.knowledge_file_ids = chosen(knowledge_file_ids)
  end

  def chosen(ids)
    whole_base? ? [] : Array(ids).compact.uniq.sort
  end

  def instructions_fit
    return if instructions.to_s.length <= MAX_INSTRUCTIONS

    errors.add(:base, I18n.t('instagram_comment_agent.errors.instructions_too_long', count: MAX_INSTRUCTIONS))
  end

  def knowledge_choice_changed?
    will_save_change_to_knowledge_scope? || will_save_change_to_knowledge_item_ids? || will_save_change_to_knowledge_file_ids?
  end

  def knowledge_choice_in_base
    return if whole_base?

    if knowledge_item_ids.empty? && knowledge_file_ids.empty?
      errors.add(:base, I18n.t('crm_ai_agents.errors.knowledge_choice_blank'))
    elsif !offered?(CrmKnowledgeItem, knowledge_item_ids) || !offered?(CrmKnowledgeFile, knowledge_file_ids)
      errors.add(:base, I18n.t('crm_ai_agents.errors.knowledge_choice_invalid'))
    end
  end

  def offered?(model, ids)
    model.offered_to(self).where(id: ids).count == ids.size
  end
end

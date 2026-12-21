# The cards a funnel campaign reaches, from its audience filter:
#
#   funnel_id  required, a funnel of the account
#   stage_ids  optional, stages of that funnel. Without it only open cards
#              (not in a won/lost stage) count; with it, the cards in the
#              chosen stages, closed ones included (e.g. "Perdido" to win back)
#   inbox_ids  optional, inbox of the card's conversation
#   label      optional, label (title) of the card's conversation
#
# Cards without a conversation are left out (there is nobody to write to), and
# each contact is reached once: the card of its latest conversation.
#
#   audience = Crm::Campaigns::Audience.new(account, funnel_id: 3, stage_ids: [7])
#   audience.error      # => nil or an i18n key of crm_campaigns.errors
#   audience.count      # => 42
#   audience.recipients # => [{ crm_task_id:, conversation_id:, contact_id: }, ...]
class Crm::Campaigns::Audience
  MAX_RECIPIENTS = 1000
  SAMPLE_SIZE = 20
  LABEL_MAX = 255

  # Plain hash with string keys and only the known fields, ids as integers. A
  # list that is not a list of ids becomes nil, so validation refuses it.
  def self.normalize(raw)
    raw = raw.respond_to?(:to_unsafe_h) ? raw.to_unsafe_h : raw
    raw = raw.is_a?(Hash) ? raw.as_json : {}
    {
      'funnel_id' => to_id(raw['funnel_id']),
      'stage_ids' => id_list(raw['stage_ids']),
      'inbox_ids' => id_list(raw['inbox_ids']),
      'label' => raw['label'].is_a?(String) ? raw['label'].strip.presence : nil
    }
  end

  def self.to_id(value)
    Crm::Followups::StepsValidator.integer(value)
  end

  def self.id_list(value)
    return [] if value.blank?
    return nil unless value.is_a?(Array)

    ids = value.map { |item| to_id(item) }
    ids.all? ? ids.uniq : nil
  end

  def initialize(account, raw)
    @account = account
    @filter = self.class.normalize(raw)
  end

  attr_reader :filter

  def funnel_id
    @filter['funnel_id']
  end

  def stage_ids
    @filter['stage_ids'] || []
  end

  def inbox_ids
    @filter['inbox_ids'] || []
  end

  def label
    @filter['label']
  end

  # First problem found, as a key of crm_campaigns.errors, or nil.
  def error
    return 'funnel_required' if funnel.nil?
    return 'stages_invalid' unless valid_stages?
    return 'inboxes_invalid' unless valid_inboxes?
    return 'label_invalid' unless valid_label?

    nil
  end

  def valid?
    error.nil?
  end

  def count
    return 0 unless valid?

    CrmTask.from(unique_tasks, :crm_tasks).count
  end

  # One hash per contact, in a stable order (card id).
  def recipients
    return [] unless valid?

    CrmTask.from(unique_tasks, :crm_tasks).order(:id).pluck(:id, :conversation_id, :contact_id).map do |task_id, conversation_id, contact_id|
      { crm_task_id: task_id, conversation_id: conversation_id, contact_id: contact_id }
    end
  end

  # A few cards of the audience to show before saving or starting.
  def sample(limit = SAMPLE_SIZE)
    return CrmTask.none unless valid?

    CrmTask.where(id: CrmTask.from(unique_tasks, :crm_tasks).select(:id))
           .includes(:stage, conversation: [:contact, :inbox])
           .order(updated_at: :desc, id: :desc)
           .limit(limit)
  end

  # How many contacts of the audience asked not to get automated messages, or marketing on WhatsApp, or are in the blacklist.
  def opted_out_count
    return 0 unless valid?

    [CrmContactOptOut, ContactBlacklistEntry, WhatsappMarketingPreference.opted_out].flat_map do |scope|
      scope.where(account_id: @account.id, contact_id: CrmTask.from(unique_tasks, :crm_tasks).select(:contact_id)).pluck(:contact_id)
    end.uniq.size
  end

  private

  def funnel
    return @funnel if defined?(@funnel)

    @funnel = funnel_id && CrmFunnel.find_by(id: funnel_id, account_id: @account.id)
  end

  def valid_stages?
    ids = @filter['stage_ids']
    return false if ids.nil?
    return true if ids.empty?

    CrmFunnelStage.where(funnel_id: funnel.id, id: ids).count == ids.size
  end

  def valid_inboxes?
    ids = @filter['inbox_ids']
    return false if ids.nil?
    return true if ids.empty?

    Inbox.where(account_id: @account.id, id: ids).count == ids.size
  end

  def valid_label?
    return true if label.nil?
    return false if label.length > LABEL_MAX

    @account.labels.exists?(title: label)
  end

  def chosen_tasks
    scope = CrmTask.joins(:conversation).where(account_id: @account.id, funnel_id: funnel.id)
                   .where(conversations: { account_id: @account.id })
    scope = stage_ids.any? ? scope.where(stage_id: stage_ids) : scope.open_tasks
    scope = scope.where(conversations: { inbox_id: inbox_ids }) if inbox_ids.any?
    scope = scope.where(conversation_id: @account.conversations.tagged_with(label).reorder(nil).select(:id)) if label
    scope
  end

  # One card per contact: the one of its most recently active conversation.
  def unique_tasks
    chosen_tasks
      .select('DISTINCT ON (conversations.contact_id) crm_tasks.id, crm_tasks.conversation_id, conversations.contact_id AS contact_id')
      .reorder(Arel.sql('conversations.contact_id, conversations.last_activity_at DESC NULLS LAST, conversations.id DESC'))
  end
end

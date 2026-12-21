# == Schema Information
#
# Table name: crm_funnel_stages
#
#  id             :bigint           not null, primary key
#  ai_description :text
#  color          :string(7)        default("#64748B"), not null
#  kind           :integer          default("open"), not null
#  meaning        :string(40)
#  name           :string(80)       not null
#  position       :integer          default(0), not null
#  created_at     :datetime         not null
#  updated_at     :datetime         not null
#  account_id     :bigint           not null
#  funnel_id      :bigint           not null
#
# Indexes
#
#  index_crm_funnel_stages_on_account_id              (account_id)
#  index_crm_funnel_stages_on_funnel_id_and_position  (funnel_id,position)
#  index_crm_funnel_stages_one_lost_per_funnel        (funnel_id) UNIQUE WHERE (kind = 2)
#  index_crm_funnel_stages_one_won_per_funnel         (funnel_id) UNIQUE WHERE (kind = 1)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (funnel_id => crm_funnels.id) ON DELETE => cascade
#
class CrmFunnelStage < ApplicationRecord
  # Red and amber are reserved for failures and pending states in the UI, so the
  # stage palette avoids them on purpose.
  PALETTE = %w[#64748B #3B82F6 #6366F1 #8B5CF6 #D946EF #06B6D4 #14B8A6 #22C55E].freeze
  DEFAULT_COLOR = PALETTE.first
  # What the stage means for the business, whatever its name. Fixed list so
  # automations and the AI can rely on it.
  MEANINGS = %w[
    new_lead contacted qualified proposal negotiation scheduled
    became_customer gave_up no_response no_show
  ].freeze
  AI_DESCRIPTION_MAX = 500

  belongs_to :account
  belongs_to :funnel, class_name: 'CrmFunnel', inverse_of: :stages
  has_many :tasks, class_name: 'CrmTask', foreign_key: :stage_id, dependent: :restrict_with_exception, inverse_of: :stage

  enum :kind, { open: 0, won: 1, lost: 2 }

  validates :name, presence: { message: ->(*) { I18n.t('crm_funnels.errors.stage_name_blank') } },
                   length: { maximum: 80, message: ->(*) { I18n.t('crm_funnels.errors.stage_name_too_long') } }
  validates :color, format: { with: /\A#[0-9a-fA-F]{6}\z/, message: ->(*) { I18n.t('crm_funnels.errors.stage_color_invalid') } }
  validates :meaning, inclusion: { in: MEANINGS, message: ->(*) { I18n.t('crm_funnels.errors.stage_meaning_invalid') } }, allow_nil: true
  validates :ai_description, length: { maximum: AI_DESCRIPTION_MAX,
                                       message: ->(*) { I18n.t('crm_funnels.errors.stage_ai_description_too_long') } }
  validate :single_closing_stage_per_kind

  before_validation :apply_defaults, on: :create
  before_validation :squish_name
  before_validation :normalize_meaning_fields
  after_destroy :remove_from_event_routes

  def closing?
    won? || lost?
  end

  def push_event_data
    { id: id, name: name, color: color, kind: kind, position: position, meaning: meaning, ai_description: ai_description }
  end

  private

  def apply_defaults
    self.account_id ||= funnel&.account_id
    self.color = DEFAULT_COLOR if color.blank?
    self.position = next_position if position.blank? || position.zero?
  end

  def next_position
    return 0 if funnel.blank? || funnel.new_record?

    (funnel.stages.where.not(id: id).maximum(:position) || -1) + 1
  end

  def squish_name
    self.name = name.squish if name.present?
  end

  # An empty choice means "no meaning".
  def normalize_meaning_fields
    self.meaning = meaning.presence
    self.ai_description = ai_description.strip.presence if ai_description.is_a?(String)
  end

  # Routes pointing to a deleted stage would move cards nowhere.
  def remove_from_event_routes
    current_funnel = CrmFunnel.find_by(id: funnel_id)
    return if current_funnel.blank? || !current_funnel.routes_to?(id)

    current_funnel.update!(event_routes: current_funnel.event_routes.reject { |_event, stage_id| stage_id.to_i == id })
  end

  def single_closing_stage_per_kind
    return unless closing? && funnel.present?
    return unless self.class.where(funnel_id: funnel_id, kind: kind).where.not(id: id).exists?

    errors.add(:kind, I18n.t("crm_funnels.errors.#{kind}_stage_taken"))
  end
end

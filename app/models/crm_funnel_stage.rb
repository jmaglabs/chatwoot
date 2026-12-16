# == Schema Information
#
# Table name: crm_funnel_stages
#
#  id         :bigint           not null, primary key
#  color      :string(7)        default("#64748B"), not null
#  kind       :integer          default("open"), not null
#  name       :string(80)       not null
#  position   :integer          default(0), not null
#  created_at :datetime         not null
#  updated_at :datetime         not null
#  account_id :bigint           not null
#  funnel_id  :bigint           not null
#
class CrmFunnelStage < ApplicationRecord
  # Red and amber are reserved for failures and pending states in the UI, so the
  # stage palette avoids them on purpose.
  PALETTE = %w[#64748B #3B82F6 #6366F1 #8B5CF6 #D946EF #06B6D4 #14B8A6 #22C55E].freeze
  DEFAULT_COLOR = PALETTE.first

  belongs_to :account
  belongs_to :funnel, class_name: 'CrmFunnel', inverse_of: :stages
  has_many :tasks, class_name: 'CrmTask', foreign_key: :stage_id, dependent: :restrict_with_exception, inverse_of: :stage

  enum :kind, { open: 0, won: 1, lost: 2 }

  validates :name, presence: { message: ->(*) { I18n.t('crm_funnels.errors.stage_name_blank') } },
                   length: { maximum: 80, message: ->(*) { I18n.t('crm_funnels.errors.stage_name_too_long') } }
  validates :color, format: { with: /\A#[0-9a-fA-F]{6}\z/, message: ->(*) { I18n.t('crm_funnels.errors.stage_color_invalid') } }
  validate :single_closing_stage_per_kind

  before_validation :apply_defaults, on: :create
  before_validation :squish_name

  def closing?
    won? || lost?
  end

  def push_event_data
    { id: id, name: name, color: color, kind: kind, position: position }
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

  def single_closing_stage_per_kind
    return unless closing? && funnel.present?
    return unless self.class.where(funnel_id: funnel_id, kind: kind).where.not(id: id).exists?

    errors.add(:kind, I18n.t("crm_funnels.errors.#{kind}_stage_taken"))
  end
end

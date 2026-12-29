# == Schema Information
#
# Table name: crm_campaigns
#
#  id               :bigint           not null, primary key
#  audience         :jsonb            not null
#  content          :text
#  finished_at      :datetime
#  kind             :string(20)       not null
#  name             :string(120)      not null
#  recipients_count :integer          default(0), not null
#  started_at       :datetime
#  status           :string(20)       default("draft"), not null
#  created_at       :datetime         not null
#  updated_at       :datetime         not null
#  account_id       :bigint           not null
#  created_by_id    :bigint
#  followup_flow_id :bigint
#  started_by_id    :bigint
#
# Indexes
#
#  index_crm_campaigns_on_account_and_lower_name  (account_id, lower((name)::text)) UNIQUE
#  index_crm_campaigns_on_account_status_created  (account_id,status,created_at)
#  index_crm_campaigns_on_followup_flow_id        (followup_flow_id)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (created_by_id => users.id) ON DELETE => nullify
#  fk_rails_...  (followup_flow_id => crm_followup_flows.id) ON DELETE => nullify
#  fk_rails_...  (started_by_id => users.id) ON DELETE => nullify
#

# "Campanha do funil": an administrator picks CRM cards (Crm::Campaigns::Audience)
# and either sends them one message (kind `message`, through Crm::Outbound) or
# enrolls them in a follow-up flow (kind `flow`, the "cadência").
#
# Born as a draft that sends nothing. Only Crm::Campaigns::Launcher (the
# administrator's explicit Start) moves it to `running`; Crm::Campaigns::ProcessJob
# then goes through the recipients and moves it to `finished`. A running
# campaign can be cancelled (Crm::Campaigns::Canceller).
class CrmCampaign < ApplicationRecord
  logs_activity name: :name, ignore: %i[status recipients_count started_at finished_at started_by_id]

  KINDS = %w[message flow].freeze
  STATUSES = %w[draft running finished cancelled].freeze
  NAME_MAX = 120
  CONTENT_MAX = Crm::Followups::StepsValidator::CONTENT_MAX
  OUTBOUND_SOURCE = 'campaign'.freeze

  belongs_to :account
  belongs_to :followup_flow, class_name: 'CrmFollowupFlow', optional: true
  belongs_to :created_by, class_name: 'User', optional: true
  belongs_to :started_by, class_name: 'User', optional: true
  has_many :recipients, class_name: 'CrmCampaignRecipient', foreign_key: :campaign_id, dependent: :delete_all, inverse_of: :campaign

  enum :kind, KINDS.index_by(&:itself), prefix: true,
                                        validate: { message: ->(*) { I18n.t('crm_campaigns.errors.kind_invalid') } }
  enum :status, STATUSES.index_by(&:itself)

  validates :name, presence: { message: ->(*) { I18n.t('crm_campaigns.errors.name_blank') } },
                   length: { maximum: NAME_MAX, message: ->(*) { I18n.t('crm_campaigns.errors.name_too_long', max: NAME_MAX) } }
  validates :name, uniqueness: { scope: :account_id, case_sensitive: false,
                                 message: ->(*) { I18n.t('crm_campaigns.errors.name_taken') } }
  validate :validate_content, if: :kind_message?
  validate :validate_flow, if: :kind_flow?
  validate :validate_audience

  before_validation :normalize

  scope :recent_first, -> { order(created_at: :desc, id: :desc) }

  def audience_filter
    Crm::Campaigns::Audience.new(account, audience)
  end

  # Only drafts change; a started campaign is history.
  def editable?
    draft?
  end

  # A running campaign, or a finished one with messages still waiting in the
  # queue or follow-up runs still going.
  def cancellable?
    running? || (finished? && pending_work?)
  end

  def deletable?
    draft? || cancelled? || (finished? && !pending_work?)
  end

  def outbound_messages
    CrmOutboundMessage.where(account_id: account_id, source_type: OUTBOUND_SOURCE, source_id: id)
  end

  def active_runs
    CrmFollowupRun.active.where(id: recipients.where.not(crm_followup_run_id: nil).select(:crm_followup_run_id))
  end

  def pending_work?
    outbound_messages.queued.exists? || active_runs.exists?
  end

  private

  def normalize
    self.name = name.squish if name.present?
    # Checked on the raw value: normalizing turns a malformed list into nil.
    @audience_error = account ? Crm::Campaigns::Audience.new(account, audience).error : nil
    self.audience = Crm::Campaigns::Audience.normalize(audience)
    self.content = nil if kind_flow?
    self.followup_flow_id = nil if kind_message?
  end

  def validate_content
    if content.blank?
      errors.add(:content, I18n.t('crm_campaigns.errors.content_blank'))
    elsif content.length > CONTENT_MAX
      errors.add(:content, I18n.t('crm_campaigns.errors.content_too_long', max: CONTENT_MAX))
    else
      unknown = content.scan(Crm::Followups::StepsValidator::VARIABLE_PATTERN).flatten
                       .reject { |name| Crm::Followups::StepsValidator::VARIABLES.include?(name) }
      errors.add(:content, I18n.t('crm_campaigns.errors.unknown_variable', name: unknown.first)) if unknown.any?
    end
  end

  # The flow may be off while the campaign is a draft; Start checks it is on.
  def validate_flow
    return if followup_flow.present? && followup_flow.account_id == account_id

    errors.add(:followup_flow, I18n.t('crm_campaigns.errors.flow_required'))
  end

  def validate_audience
    return unless will_save_change_to_audience? || new_record?

    errors.add(:audience, I18n.t("crm_campaigns.errors.#{@audience_error}")) if @audience_error
  end
end

# == Schema Information
#
# Table name: crm_followup_flows
#
#  id             :bigint           not null, primary key
#  activated_at   :datetime
#  active         :boolean          default(FALSE), not null
#  description    :text
#  name           :string(120)      not null
#  runs_count     :integer          default(0), not null
#  steps          :jsonb            not null
#  stop_on_reply  :boolean          default(TRUE), not null
#  trigger_config :jsonb            not null
#  trigger_type   :string(40)       not null
#  created_at     :datetime         not null
#  updated_at     :datetime         not null
#  account_id     :bigint           not null
#  created_by_id  :bigint
#
# A follow-up flow: a trigger plus linked steps (wait, send a message,
# branch, classify the reply, act on the card/conversation, repeat, end).
# Flows are born switched off; nothing is sent to customers until an
# administrator turns one on.
class CrmFollowupFlow < ApplicationRecord
  logs_activity name: :name, ignore: %i[runs_count activated_at], pause: 1.hour

  # appointment_no_show is reserved for the agenda (wave 3): accepted, never fired yet.
  TRIGGER_TYPES = %w[manual silence stage_entered case_opened lead_received appointment_no_show].freeze
  SILENCE_HOURS = (1..720)
  NAME_MAX = 120
  DESCRIPTION_MAX = 1000

  belongs_to :account
  belongs_to :created_by, class_name: 'User', optional: true
  has_many :runs, class_name: 'CrmFollowupRun', foreign_key: :flow_id, dependent: :delete_all, inverse_of: :flow

  validates :name, presence: { message: ->(*) { I18n.t('crm_followups.errors.name_blank') } },
                   length: { maximum: NAME_MAX, message: ->(*) { I18n.t('crm_followups.errors.name_too_long', max: NAME_MAX) } }
  validates :name, uniqueness: { scope: :account_id, case_sensitive: false,
                                 message: ->(*) { I18n.t('crm_followups.errors.name_taken') } }
  validates :description, length: { maximum: DESCRIPTION_MAX,
                                    message: ->(*) { I18n.t('crm_followups.errors.description_too_long', max: DESCRIPTION_MAX) } }
  validates :trigger_type, inclusion: { in: TRIGGER_TYPES, message: ->(*) { I18n.t('crm_followups.errors.trigger_invalid') } }
  validate :validate_trigger_config, unless: :only_switching_off?
  validate :validate_steps, unless: :only_switching_off?
  validate :steps_present_when_active

  before_validation :normalize
  before_save :track_activation
  before_destroy :cancel_active_runs_before_destroy
  after_update_commit :cancel_runs_when_deactivated, if: -> { saved_change_to_active? && !active? }

  scope :active, -> { where(active: true) }
  scope :triggered_by, ->(type) { where(trigger_type: type) }

  # Problems found in the steps, as `{ step_id:, message: }`.
  def step_errors
    @step_errors || []
  end

  # The steps as a graph, also for flows still saved as a tree.
  def graph
    Crm::Followups::StepGraph.new(steps)
  end

  # Whether there is something to run.
  def steps?
    graph.first_step_id.present?
  end

  def config_value(key)
    (trigger_config || {})[key.to_s]
  end

  def config_id(key)
    Crm::Followups::StepsValidator.integer(config_value(key))
  end

  def inbox_ids
    Array(config_value('inbox_ids')).filter_map { |id| Crm::Followups::StepsValidator.integer(id) }
  end

  # Automatic triggers only enroll conversations for events that happened
  # after the flow was turned on, so turning a flow on never sweeps the
  # conversations that were already waiting.
  def enrolls_events_at?(time)
    active? && activated_at.present? && time.present? && time >= activated_at
  end

  def active_runs
    runs.active
  end

  # Cancels every running/waiting run of this flow (and its queued messages).
  def cancel_active_runs!(reason)
    active_runs.find_each { |run| Crm::Followups::Runner.new(run).cancel!(reason) }
  end

  # True while the flow still has an "open a case" step saved before cases
  # became AI-only; it runs as a handoff alert and turns into one on save.
  def legacy_case_step?
    graph.blocks.any? { |step| legacy_action?(step) }
  end

  private

  def legacy_action?(step)
    step['type'] == 'action' && Crm::Followups::StepsValidator::LEGACY_ACTION_KINDS.key?(step['kind'])
  end

  def upgrade_legacy_actions
    return unless legacy_case_step?

    copy = graph.to_h.deep_dup
    copy['blocks'].each { |step| step['kind'] = Crm::Followups::StepsValidator::LEGACY_ACTION_KINDS[step['kind']] if legacy_action?(step) }
    self.steps = copy
  end

  # New steps are saved as a graph. A flow saved as a tree stays as it is until
  # its steps change: it runs the same way, and the version before the board can
  # still read it.
  def convert_steps
    self.steps = [] if steps.nil?
    return unless steps.is_a?(Array) && (new_record? || will_save_change_to_steps?)

    self.steps = Crm::Followups::TreeConverter.call(steps)
  end

  def normalize
    self.name = name.squish if name.present?
    self.trigger_config = {} unless trigger_config.is_a?(Hash)
    convert_steps
    upgrade_legacy_actions unless only_switching_off?
  end

  # A flow sends messages on its own, so it can always be turned off, also when
  # a stage, agent or inbox it uses no longer exists.
  def only_switching_off?
    persisted? && active_in_database && changed == ['active']
  end

  def track_activation
    return unless will_save_change_to_active?

    if active?
      self.activated_at = Time.current unless will_save_change_to_activated_at?
    else
      self.activated_at = nil
    end
  end

  def validate_trigger_config
    case trigger_type
    when 'silence' then validate_silence_config
    when 'stage_entered' then validate_stage_config
    when 'lead_received' then validate_lead_source_config
    end
  end

  def validate_silence_config
    hours = config_id('silence_hours')
    errors.add(:trigger_config, I18n.t('crm_followups.errors.silence_hours', min: SILENCE_HOURS.min, max: SILENCE_HOURS.max)) unless
      hours && SILENCE_HOURS.cover?(hours)
    ids = config_value('inbox_ids')
    return if ids.blank?

    valid = ids.is_a?(Array) && inbox_ids.size == ids.size &&
            Inbox.where(account_id: account_id, id: inbox_ids).count == inbox_ids.uniq.size
    errors.add(:trigger_config, I18n.t('crm_followups.errors.inboxes_invalid')) unless valid
  end

  def validate_stage_config
    funnel_id = config_id('funnel_id')
    stage_id = config_id('stage_id')
    valid = funnel_id && stage_id &&
            CrmFunnelStage.joins(:funnel).exists?(id: stage_id, funnel_id: funnel_id, crm_funnels: { account_id: account_id })
    errors.add(:trigger_config, I18n.t('crm_followups.errors.trigger_stage')) unless valid
  end

  def validate_lead_source_config
    raw = config_value('lead_source_id')
    return if raw.blank?

    lead_source_id = config_id('lead_source_id')
    valid = lead_source_id && CrmLeadSource.exists?(account_id: account_id, id: lead_source_id)
    errors.add(:trigger_config, I18n.t('crm_followups.errors.lead_source_invalid')) unless valid
  end

  def validate_steps
    @step_errors = Crm::Followups::StepsValidator.new(steps, account_id: account_id, active: active?).errors
    @step_errors.map { |error| error[:message] }.uniq.each { |message| errors.add(:steps, message) }
  end

  def steps_present_when_active
    return if !active? || steps?

    errors.add(:active, I18n.t('crm_followups.errors.steps_required_to_activate'))
  end

  def cancel_runs_when_deactivated
    cancel_active_runs!('flow_deactivated')
  end

  def cancel_active_runs_before_destroy
    cancel_active_runs!('flow_deleted')
  end
end

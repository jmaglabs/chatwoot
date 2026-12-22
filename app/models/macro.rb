# == Schema Information
#
# Table name: macros
#
#  id            :bigint           not null, primary key
#  actions       :jsonb            not null
#  name          :string           not null
#  short_code    :string
#  visibility    :integer          default("personal")
#  created_at    :datetime         not null
#  updated_at    :datetime         not null
#  account_id    :bigint           not null
#  created_by_id :bigint
#  updated_by_id :bigint
#
# Indexes
#
#  index_macros_on_account_id                 (account_id)
#  index_macros_on_account_id_and_short_code  (account_id, lower((short_code)::text)) UNIQUE WHERE (short_code IS NOT NULL)
#
class Macro < ApplicationRecord
  audited associated_with: :account, redacted: %i[actions]
  include Rails.application.routes.url_helpers

  belongs_to :account
  belongs_to :created_by,
             class_name: :User, optional: true, inverse_of: :macros
  belongs_to :updated_by,
             class_name: :User, optional: true
  has_many_attached :files
  has_many :runs, class_name: 'MacroRun', dependent: :nullify

  enum :visibility, { personal: 0, global: 1 }

  # Same format as a canned response shortcut. Optional; a canned response may share it.
  SHORT_CODE_MIN_LENGTH = 2

  before_validation :normalize_short_code
  validate :json_actions_format
  validate :silence_steps_format
  validate :short_code_format, if: -> { short_code.present? }

  ACTIONS_ATTRS = %w[send_message add_label assign_team assign_agent mute_conversation change_status remove_label remove_assigned_agent
                     remove_assigned_team resolve_conversation snooze_conversation change_priority send_email_transcript
                     send_attachment add_private_note send_webhook_event wait_for_silence].freeze

  # What each action needs in the role of who runs the macro; the others are open to everyone.
  ACTION_PERMISSIONS = {
    'conversation_reply' => %w[send_message send_attachment],
    'conversation_assign' => %w[assign_team assign_agent remove_assigned_agent remove_assigned_team],
    'conversation_update' => %w[add_label remove_label mute_conversation change_status resolve_conversation snooze_conversation change_priority],
    'conversation_export' => %w[send_email_transcript]
  }.freeze

  def self.permissions_for(actions)
    names = Array(actions).pluck('action_name')
    ACTION_PERMISSIONS.select { |_, needed_by| names.intersect?(needed_by) }.keys
  end

  def set_visibility(user, params)
    self.visibility = params[:visibility]
    self.visibility = :personal if user.agent?
  end

  def self.with_visibility(user, _params)
    records = Current.account.macros.global
    records = records.or(personal.where(created_by_id: user.id, account_id: Current.account.id))
    records.order(:id)
  end

  def self.current_page(params)
    params[:page] || 1
  end

  # Has a step that waits for the customer's silence: it runs through Macros::Runner.
  def waits_for_silence?
    actions.is_a?(Array) && actions.any? { |action| Macros::SilenceStep.wait?(action) }
  end

  def file_base_data
    files.map do |file|
      {
        id: file.id,
        macro_id: id,
        file_type: file.content_type,
        account_id: account_id,
        file_url: url_for(file),
        blob_id: file.blob_id,
        filename: file.filename.to_s
      }
    end
  end

  private

  def normalize_short_code
    self.short_code = short_code.to_s.strip.presence
  end

  def short_code_format
    if short_code.length < SHORT_CODE_MIN_LENGTH
      errors.add(:short_code, I18n.t('macros.short_code.too_short', count: SHORT_CODE_MIN_LENGTH))
    elsif Macro.where(account_id: account_id).where.not(id: id).exists?(['lower(short_code) = ?', short_code.downcase])
      errors.add(:short_code, I18n.t('macros.short_code.taken'))
    end
  end

  def json_actions_format
    return if actions.blank?

    attributes = actions.map { |obj, _| obj['action_name'] }
    actions = attributes - ACTIONS_ATTRS

    errors.add(:actions, "Macro execution actions #{actions.join(',')} not supported.") if actions.any?
  end

  def silence_steps_format
    return unless waits_for_silence?

    waits = actions.select { |action| Macros::SilenceStep.wait?(action) }
    errors.add(:actions, I18n.t('macros.silence.errors.duration')) unless waits.all? { |action| Macros::SilenceStep.duration(action) }
    errors.add(:actions, I18n.t('macros.silence.errors.last_step')) if Macros::SilenceStep.wait?(actions.last)
  end
end

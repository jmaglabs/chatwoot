# == Schema Information
#
# Table name: macro_runs
#
#  id                   :bigint           not null, primary key
#  actions              :jsonb            not null
#  cursor               :integer          default(0), not null
#  end_reason           :string(60)
#  ended_at             :datetime
#  macro_name           :string           not null
#  resolved_before_wait :boolean          default(FALSE), not null
#  status               :integer          default("running"), not null
#  waiting_since        :datetime
#  wake_at              :datetime
#  created_at           :datetime         not null
#  updated_at           :datetime         not null
#  account_id           :bigint           not null
#  cancelled_by_id      :bigint
#  conversation_id      :bigint           not null
#  macro_id             :bigint
#  since_message_id     :bigint
#  user_id              :bigint
#
# Indexes
#
#  index_macro_runs_on_account_id          (account_id)
#  index_macro_runs_on_cancelled_by_id     (cancelled_by_id)
#  index_macro_runs_on_conversation_id     (conversation_id)
#  index_macro_runs_on_macro_id            (macro_id)
#  index_macro_runs_on_status_and_wake_at  (status,wake_at)
#  index_macro_runs_on_user_id             (user_id)
#  uniq_active_macro_run                   (conversation_id,macro_id) UNIQUE WHERE (status = ANY (ARRAY[0, 1]))
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (cancelled_by_id => users.id) ON DELETE => nullify
#  fk_rails_...  (conversation_id => conversations.id) ON DELETE => cascade
#  fk_rails_...  (macro_id => macros.id) ON DELETE => nullify
#  fk_rails_...  (user_id => users.id) ON DELETE => nullify
#
# `cursor` is the step to run next (or the step the run is waiting at).
# `actions` and `files` are copies: they answer to Macros::ExecutionService like
# the macro itself, and survive its edition or removal.
class MacroRun < ApplicationRecord
  CABLE_EVENT = 'macro_run.updated'.freeze
  # A running pass takes seconds: past this, its worker died.
  STALE_RUNNING = 10.minutes

  belongs_to :account
  belongs_to :conversation
  belongs_to :macro, optional: true
  # Who started the macro: the steps run in their name.
  belongs_to :user, optional: true
  belongs_to :cancelled_by, class_name: 'User', optional: true
  has_many_attached :files

  enum :status, { running: 0, waiting: 1, completed: 2, cancelled: 3 }

  scope :active, -> { where(status: [:running, :waiting]) }
  scope :due, ->(now = Time.current) { waiting.where(wake_at: ..now).or(running.where(updated_at: ...(now - STALE_RUNNING))) }

  after_commit :broadcast_update, if: -> { saved_change_to_status? || saved_change_to_wake_at? }

  # Nil when the same macro is already running or waiting in the conversation.
  def self.start(macro:, conversation:, user:)
    transaction(requires_new: true) do
      run = create!(account_id: macro.account_id, conversation: conversation, macro: macro, user: user,
                    macro_name: macro.name, actions: macro.actions)
      blobs = macro.files.blobs.where(id: run.attachment_blob_ids)
      run.files.attach(blobs) if blobs.any?
      run
    end
  rescue ActiveRecord::RecordNotUnique
    nil
  end

  def active?
    running? || waiting?
  end

  def stale?
    running? && updated_at < STALE_RUNNING.ago
  end

  def step
    actions[cursor]
  end

  def attachment_blob_ids
    actions.select { |action| action['action_name'] == 'send_attachment' }.flat_map { |action| Array(action['action_params']) }
  end

  def finish!(status, reason, cancelled_by: nil)
    update!(status: status, end_reason: reason, ended_at: Time.current, wake_at: nil, cancelled_by: cancelled_by)
    # The messages already sent keep their own link to the files.
    ActiveRecord.after_all_transactions_commit { files.purge_later } if files.attached?
    true
  end

  private

  def broadcast_update
    tokens = conversation.inbox.members.pluck(:pubsub_token) + account.administrators.pluck(:pubsub_token)
    tokens = (tokens << user&.pubsub_token).compact.uniq
    return if tokens.empty?

    ActionCableBroadcastJob.perform_later(tokens, CABLE_EVENT, { account_id: account_id, conversation_id: conversation.display_id })
  end
end

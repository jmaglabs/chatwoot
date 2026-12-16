class SupportCase < ApplicationRecord
  belongs_to :conversation
  belongs_to :opened_by, class_name: 'User', optional: true
  belongs_to :resolved_by, class_name: 'User', optional: true
  belongs_to :source_message, class_name: 'Message', optional: true

  scope :open, -> { where(resolved_at: nil) }
  scope :resolved, -> { where.not(resolved_at: nil) }

  validates :title, presence: true, length: { maximum: 160 }
  validates :details, presence: true, length: { maximum: 4000 }
  validates :resolution, presence: true, length: { maximum: 4000 }, if: :resolved_at?
  after_create_commit :dispatch_created_event
  after_update_commit :enqueue_pilot_reply, if: :saved_change_to_resolved_at?

  def resolve!(resolution:, user:)
    with_lock do
      if resolved_at?
        errors.add(:base, :invalid)
        raise ActiveRecord::RecordInvalid, self
      end

      update!(resolution: resolution, resolved_at: Time.current, resolved_by: user)
    end
  end

  private

  def dispatch_created_event
    Rails.configuration.dispatcher.dispatch(
      Events::Types::SUPPORT_CASE_CREATED, Time.zone.now,
      support_case: self, conversation: conversation, account: conversation.account, performed_by: Current.executed_by
    )
  end

  def enqueue_pilot_reply
    return unless source_message_id? && resolved_at?

    SupportTriage::ReplyJob.perform_later(id)
  end
end

# == Schema Information
#
# Table name: instagram_comment_automation_runs
#
#  id                   :bigint           not null, primary key
#  ai_asked_at          :datetime
#  ai_reply             :text
#  attempts             :integer          default(0), not null
#  direct_sent_at       :datetime
#  error_code           :string(60)
#  finished_at          :datetime
#  needs_approval       :boolean          default(FALSE), not null
#  public_replied_at    :datetime
#  created_at           :datetime         not null
#  updated_at           :datetime         not null
#  account_id           :bigint           not null
#  approved_by_id       :bigint
#  automation_id        :bigint           not null
#  conversation_id      :bigint
#  instagram_comment_id :bigint           not null
#  person_external_id   :string           not null
#
# Indexes
#
#  idx_on_instagram_comment_id_4724093f01                      (instagram_comment_id) UNIQUE
#  index_instagram_automation_runs_on_created_at               (automation_id,created_at)
#  index_instagram_automation_runs_on_person                   (automation_id,person_external_id)
#  index_instagram_comment_automation_runs_on_account_id       (account_id)
#  index_instagram_comment_automation_runs_on_approved_by_id   (approved_by_id)
#  index_instagram_comment_automation_runs_on_conversation_id  (conversation_id)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (approved_by_id => users.id) ON DELETE => nullify
#  fk_rails_...  (automation_id => instagram_comment_automations.id) ON DELETE => cascade
#  fk_rails_...  (conversation_id => conversations.id) ON DELETE => nullify
#  fk_rails_...  (instagram_comment_id => instagram_comments.id) ON DELETE => cascade
#

# One comment that an automation answered, or tried to. A comment is answered by one automation, once.
class InstagramCommentAutomationRun < ApplicationRecord
  # Not a failure: the comment is for the team to answer.
  TEAM_CODES = %w[answered_by_team ai_complaint ai_price ai_offense ai_unsure ai_limit ai_contact_blocked ai_discarded].freeze

  belongs_to :account
  belongs_to :automation, class_name: 'InstagramCommentAutomation', inverse_of: :runs
  belongs_to :instagram_comment
  belongs_to :conversation, optional: true
  # Who published the reply that the AI suggested.
  belongs_to :approved_by, class_name: 'User', optional: true

  scope :failed, -> { where.not(finished_at: nil).where.not(error_code: [nil, *TEAM_CODES]) }
  scope :not_failed, -> { where(finished_at: nil).or(where(error_code: nil)) }
  scope :done, -> { where.not(finished_at: nil).where(error_code: nil) }
  scope :left_for_team, -> { where.not(finished_at: nil).where(error_code: TEAM_CODES - ['answered_by_team']) }
  scope :to_approve, -> { where(finished_at: nil, needs_approval: true).joins(:instagram_comment).merge(InstagramComment.awaiting_reply) }

  def finish!(error_code = nil)
    update!(finished_at: Time.current, error_code: error_code)
  end

  def status
    return unfinished_status if finished_at.nil?
    return 'done' if error_code.nil?

    TEAM_CODES.include?(error_code) ? 'for_team' : 'failed'
  end

  # Past the 7 days of Instagram, only the public reply that was approved goes.
  def direct_pending?
    automation.direct_text.present? && direct_sent_at.nil? && (!automation.ai? || instagram_comment.private_repliable?)
  end

  private

  def unfinished_status
    return 'waiting' unless needs_approval

    instagram_comment.awaiting_reply? ? 'to_approve' : 'for_team'
  end
end

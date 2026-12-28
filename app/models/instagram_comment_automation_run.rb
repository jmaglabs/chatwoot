# == Schema Information
#
# Table name: instagram_comment_automation_runs
#
#  id                   :bigint           not null, primary key
#  attempts             :integer          default(0), not null
#  direct_sent_at       :datetime
#  error_code           :string(60)
#  finished_at          :datetime
#  public_replied_at    :datetime
#  created_at           :datetime         not null
#  updated_at           :datetime         not null
#  account_id           :bigint           not null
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
#  index_instagram_comment_automation_runs_on_conversation_id  (conversation_id)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (automation_id => instagram_comment_automations.id) ON DELETE => cascade
#  fk_rails_...  (conversation_id => conversations.id) ON DELETE => nullify
#  fk_rails_...  (instagram_comment_id => instagram_comments.id) ON DELETE => cascade
#

# One comment that an automation answered, or tried to. A comment is answered by one automation, once.
class InstagramCommentAutomationRun < ApplicationRecord
  belongs_to :account
  belongs_to :automation, class_name: 'InstagramCommentAutomation', inverse_of: :runs
  belongs_to :instagram_comment
  belongs_to :conversation, optional: true

  scope :failed, -> { where.not(finished_at: nil).where.not(error_code: nil) }
  scope :not_failed, -> { where(finished_at: nil).or(where(error_code: nil)) }
  scope :done, -> { where.not(finished_at: nil).where(error_code: nil) }

  def finish!(error_code = nil)
    update!(finished_at: Time.current, error_code: error_code)
  end

  def status
    return 'waiting' if finished_at.nil?

    error_code ? 'failed' : 'done'
  end
end

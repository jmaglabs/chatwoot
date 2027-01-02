# The overview of the social networks counts the comments and the reviews of a period, and what waits for the team
# right now: the replies of the AI to approve and the comments an automation left to a person. The last two also
# serve the page of the comments and the summary of what needs the person.
class AddSocialOverviewIndexes < ActiveRecord::Migration[7.1]
  disable_ddl_transaction!

  def change
    add_index :instagram_comments, [:inbox_id, :commented_at], algorithm: :concurrently, if_not_exists: true
    add_index :google_business_reviews, [:account_id, :reviewed_at], algorithm: :concurrently, if_not_exists: true
    add_index :instagram_comment_automation_runs, [:account_id, :instagram_comment_id],
              where: 'finished_at IS NULL AND needs_approval', name: 'index_instagram_automation_runs_to_approve',
              algorithm: :concurrently, if_not_exists: true
    add_index :instagram_comment_automation_runs, [:error_code, :instagram_comment_id],
              where: 'finished_at IS NOT NULL AND error_code IS NOT NULL', name: 'index_instagram_automation_runs_on_error_code',
              algorithm: :concurrently, if_not_exists: true
  end
end

# Fills the ads page with the ads already received: the work runs in the
# background (Crm::Ads::BackfillJob), so the deploy does not wait for it.
class BackfillCrmAds < ActiveRecord::Migration[8.0]
  def up
    Crm::Ads::BackfillJob.perform_later
  end

  def down; end
end

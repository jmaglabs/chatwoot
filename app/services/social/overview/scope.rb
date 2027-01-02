# What of the social networks a person may see in the overview, by the rule of each page: the comments and the reviews
# are of who answers them, the posts made here of who manages the networks, and the automations and the ads of the
# administrators. The inboxes are always the ones the person works with (SocialInboxes).
class Social::Overview::Scope
  attr_reader :account, :account_user

  def initialize(account:, account_user:, inboxes:)
    @account = account
    @account_user = account_user
    @assigned = inboxes
  end

  def administrator?
    account_user&.administrator? || false
  end

  def allowed?(permission)
    account_user&.allowed?(permission) || false
  end

  # Instagram and pages of Facebook, with what SocialPresenter.inbox reads of each one.
  def inboxes
    @inboxes ||= inbox_relation.includes(:channel, account: :facebook_pages).order(:name, :id).to_a
  end

  def inbox_relation
    return Inbox.none unless allowed?('attendance_view') || allowed?('social_manage')

    SocialInboxes.of(@assigned, account)
  end

  def inbox_ids
    inboxes.map(&:id)
  end

  # { inbox id => 'instagram' or 'facebook' }
  def networks
    @networks ||= inboxes.to_h { |inbox| [inbox.id, SocialPresenter.network(inbox)] }
  end

  # Every profile of Google of the account, also the ones its login no longer reaches.
  def google_profiles
    @google_profiles ||= if allowed?('attendance_view')
                           GoogleBusinessProfile.where(account_id: account.id).includes(:google_business_connection).order(:title, :id).to_a
                         else
                           []
                         end
  end

  # The ad accounts, for the administrators of an account with the ads.
  def ad_accounts
    @ad_accounts ||= ads? ? CrmAdAccount.where(account_id: account.id).order(:name, :id).to_a : []
  end

  # The posts and stories made here that the person sees (SocialAccess).
  def publications
    SocialAccess.publications(account, inbox_relation, publishing_profiles)
  end

  # The networks the person posts to, named one by one. Every network of a post the person sees is one of these, so
  # what is counted by network can start here, where the database goes straight to them.
  def own_targets
    SocialPublicationTarget.where(inbox_id: inbox_ids).or(SocialPublicationTarget.where(google_business_profile_id: publishing_profiles.ids))
  end

  def comments?
    allowed?('attendance_view') && inboxes.any?
  end

  def posts?
    inboxes.any?
  end

  def publications?
    allowed?('social_manage') && (inboxes.any? || publishing_profiles.exists?)
  end

  def automations?
    administrator? && inboxes.any?
  end

  def reviews?
    google_profiles.any? { |profile| profile.lost_at.nil? }
  end

  def ads?
    administrator? && AccountModules.enabled?(account, 'crm_ads')
  end

  private

  def publishing_profiles
    SocialAccess.google_profiles(account, account_user)
  end
end

# Numbers of the "Visão geral" of the social networks: what is kept here about the profiles the account connected, each
# block under the rule of its own page. A block the person may not open, or of a network that is not connected, is nil.
# Nothing here asks the networks: what is read from them comes apart.
#
#   period        the days covered, in the time zone of the account, and the same number of days right before them:
#                 every number of a period comes as { value:, previous: }
#   comments      Social::Overview::Comments       who answers the comments
#   posts         Social::Overview::Posts          who answers the comments or manages the networks
#   publications  Social::Overview::Publications   who manages the networks
#   automations   Social::Overview::Automations    administrators
#   reviews       Social::Overview::Reviews        who answers the reviews of Google
#   ads           Social::Overview::Ads            administrators
#   connections   the profiles behind the numbers and whether each one still answers
#   missing       what an administrator could still connect
class Social::Overview
  # inboxes: the ones the person works with (User#assigned_inboxes).
  def initialize(account:, account_user:, inboxes:, days: nil)
    @scope = Scope.new(account: account, account_user: account_user, inboxes: inboxes)
    @span = Span.new(account, days)
  end

  def perform
    { period: @span.data, **blocks, **Connections.new(@scope).perform }
  end

  private

  def blocks
    { comments: Comments, posts: Posts, publications: Publications, automations: Automations, reviews: Reviews, ads: Ads }
      .to_h { |name, block| [name, (block.new(@scope, @span).perform if @scope.public_send(:"#{name}?"))] }
  end
end

# Who gets the live changes of the contacts. Everyone of the account shares one stream; when some
# role hides the contact list, they go one by one to who sees it.
class Contacts::Audience
  def self.tokens(account)
    hidden_from = account.account_users.agent.joins(:custom_role).includes(:custom_role)
                         .reject { |account_user| account_user.allowed?('contact_view') }.map(&:user_id)
    return ["account_#{account.id}"] if hidden_from.empty?

    account.users.where.not(id: hidden_from).pluck(:pubsub_token).compact
  end
end

# The items chosen for a bulk action, frozen at the moment of the choice: what the
# person sees in the confirmation is exactly what the action reaches, even when new
# items enter the filter afterwards. Belongs to one user in one account.
class BulkOperations::Selection
  TTL = 1.hour
  TYPES = %w[Contact Company].freeze

  class Expired < StandardError; end
  class UnknownType < StandardError; end

  attr_reader :id, :type, :item_ids

  def self.scope_for(account, type)
    case type
    when 'Contact' then account.contacts
    when 'Company' then account.companies
    else raise UnknownType, "Unknown type: #{type}"
    end
  end

  # ids: the rows marked on the pages. Without them, everything in the filters.
  def self.create!(account:, user:, type:, ids: nil, filters: {})
    scope = scope_for(account, type)
    records = if ids
                scope.where(id: ids)
              elsif type == 'Contact'
                ContactListFinder.new(account, user, filters).perform
              else
                CompanyListFinder.new(account, filters).perform
              end
    new(account: account, user: user, id: SecureRandom.uuid, type: type, item_ids: records.reorder(nil).distinct.pluck(:id)).tap(&:save)
  end

  def self.find!(account:, user:, id:)
    stored = Redis::Alfred.get(key(account, user, id))
    raise Expired if stored.blank?

    data = JSON.parse(stored)
    new(account: account, user: user, id: id, type: data['type'], item_ids: data['ids'])
  end

  def self.key(account, user, id)
    format(Redis::Alfred::BULK_SELECTION, account_id: account.id, user_id: user.id, id: id)
  end

  def initialize(account:, user:, id:, type:, item_ids:)
    @account = account
    @user = user
    @id = id
    @type = type
    @item_ids = item_ids
  end

  def save
    Redis::Alfred.set(self.class.key(@account, @user, @id), { type: @type, ids: @item_ids }.to_json, ex: TTL)
  end

  # Once per selection: a second click cannot run the same action again.
  def claim!
    raise Expired unless Redis::Alfred.delete(self.class.key(@account, @user, @id)).to_i.positive?
  end

  def count
    @item_ids.size
  end

  # What a deletion takes along (contacts) or only unlinks (companies).
  def related_counts
    if @type == 'Contact'
      { conversations_count: count_related(@account.conversations, :contact_id) }
    else
      { contacts_count: count_related(@account.contacts, :company_id) }
    end
  end

  private

  def count_related(scope, column)
    @item_ids.each_slice(5000).sum { |ids| scope.where(column => ids).count }
  end
end

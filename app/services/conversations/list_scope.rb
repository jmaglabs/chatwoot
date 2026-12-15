class Conversations::ListScope
  class InvalidFilters < StandardError; end

  CHANNELS = %w[email non_email].freeze
  UNREAD_VALUES = [true, false, 'true', 'false'].freeze

  def self.valid?(params)
    (params[:channel_scope].nil? || CHANNELS.include?(params[:channel_scope])) &&
      (params[:unread_only].nil? || UNREAD_VALUES.include?(params[:unread_only]))
  end

  def initialize(account, params)
    raise InvalidFilters, I18n.t('conversation.invalid_list_filters') unless self.class.valid?(params)

    @account = account
    @params = params
  end

  def apply(conversations)
    scope = filter_by_channel(conversations)
    return scope.with_unread_messages if @params[:unread_only].to_s == 'true'

    scope
  end

  private

  def filter_by_channel(conversations)
    return conversations unless CHANNELS.include?(@params[:channel_scope])

    email_inboxes = @account.inboxes.where(channel_type: 'Channel::Email').select(:id)
    return conversations.where(inbox_id: email_inboxes) if @params[:channel_scope] == 'email'

    conversations.where.not(inbox_id: email_inboxes)
  end
end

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

  # Email conversations belong to the Webmail: every conversation list and
  # count leaves them out unless the Webmail asks for them (channel_scope=email).
  def filter_by_channel(conversations)
    return Conversations::ChannelRule.email(conversations, @account) if @params[:channel_scope] == 'email'

    Conversations::ChannelRule.channels(conversations, @account)
  end
end

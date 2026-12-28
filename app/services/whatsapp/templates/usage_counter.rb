# How many times people of the account sent each WhatsApp template, so the picker shows the most used first.
# Only sends by a person count: automatic charges and reminders have no sender, and a campaign carries its campaign_id.
# Read with the index index_messages_on_account_sent_templates and kept in the cache for a few minutes.
class Whatsapp::Templates::UsageCounter
  RECENT_WINDOW = 90.days
  CACHE_TTL = 10.minutes

  FIELDS = %i[name language recent_count total_count].freeze
  NAME = "messages.additional_attributes -> 'template_params' ->> 'name'".freeze
  LANGUAGE = "messages.additional_attributes -> 'template_params' ->> 'language'".freeze

  pattr_initialize [:inbox!]

  # Only the templates of this inbox, so the names of an inbox the person cannot see never leave.
  def perform
    account_usage.select { |usage| inbox_templates.include?(usage.values_at(:name, :language)) }
  end

  private

  def account_usage
    Rails.cache.fetch("whatsapp:template_usage:#{inbox.account_id}", expires_in: CACHE_TTL, race_condition_ttl: 30.seconds) { count }
  end

  def count
    recent = ActiveRecord::Base.sanitize_sql_array(['COUNT(*) FILTER (WHERE messages.created_at >= ?)', RECENT_WINDOW.ago])

    sent_by_people.group(Arel.sql(NAME), Arel.sql(LANGUAGE))
                  .pluck(Arel.sql(NAME), Arel.sql(LANGUAGE), Arel.sql(recent), Arel.sql('COUNT(*)'))
                  .map { |row| FIELDS.zip(row).to_h }
  end

  def sent_by_people
    Message.unscoped
           .where(account_id: inbox.account_id, sender_type: 'User')
           .where("(messages.additional_attributes -> 'template_params') IS NOT NULL")
           .where("messages.additional_attributes -> 'campaign_id' IS NULL")
  end

  def inbox_templates
    @inbox_templates ||= stored_templates.grep(Hash).to_set { |template| template.values_at('name', 'language') }
  end

  # API inboxes keep their own templates in the additional attributes.
  def stored_templates
    channel = inbox.channel
    Array.wrap(channel.try(:message_templates).presence || channel.try(:additional_attributes).try(:[], 'message_templates'))
  end
end

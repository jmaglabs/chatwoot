# Records when a message reaches each step (sent to the platform, delivered,
# read, failed, edited, deleted) in message_status_events. Every channel
# changes these columns through ActiveRecord, so one callback covers the
# webhooks (Cloud API, WAHA, others) and the senders.
#
# Recording is best effort: an error here is logged and never stops the
# message from being saved or delivered.
module MessageStatusTracking
  extend ActiveSupport::Concern

  TRACKED_STATUSES = %w[delivered read failed].freeze

  included do
    has_many :status_events, class_name: 'MessageStatusEvent', dependent: :delete_all
    after_commit :record_status_events, on: [:create, :update]
  end

  private

  def record_status_events
    events = status_event_names
    return if events.empty?

    now = Time.current
    rows = events.map do |event|
      { account_id: account_id, message_id: id, event: event, occurred_at: now, created_at: now,
        external_error: (external_error.presence if event == 'failed') }
    end
    MessageStatusEvent.insert_all(rows) # rubocop:disable Rails/SkipsModelValidations
  rescue StandardError => e
    Rails.logger.error("[MessageStatusTracking] message #{id}: #{e.class} #{e.message}")
  end

  def status_event_names
    return [] if activity?

    names = []
    names.concat(delivery_event_names) if track_delivery?
    names << 'edited' if content_flag_turned_on?('is_edited')
    names << 'deleted' if content_flag_turned_on?('deleted')
    names
  end

  def track_delivery?
    (outgoing? || template?) && !private?
  end

  def delivery_event_names
    names = []
    names << 'sent_to_platform' if source_id_now_present?
    names << status if status_now_tracked?
    names
  end

  def source_id_now_present?
    change = saved_change_to_source_id
    change.present? && change.first.blank? && change.last.present?
  end

  def status_now_tracked?
    saved_change_to_status? && TRACKED_STATUSES.include?(status)
  end

  def content_flag_turned_on?(key)
    return false unless saved_change_to_content_attributes?

    before, after = saved_change_to_content_attributes.map { |attrs| (attrs || {}).with_indifferent_access }
    boolean = ActiveModel::Type::Boolean.new
    boolean.cast(after[key]) == true && boolean.cast(before[key]) != true
  end
end

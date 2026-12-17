# Sends one crm_conversion_events row to Meta (one attempt) and records the
# outcome on the row:
# - sent: Meta answered 2xx;
# - skipped (with skip_reason): the account, inbox or event is not ready, so
#   nothing goes out (module off, sending off, no token, terms not accepted,
#   no dataset, inbox not supported, no ad click, purchase without value);
# - expired: older than 6 days and 20 hours (Meta refuses after 7 days);
# - failed: Meta refused or did not answer. `retryable` says whether trying
#   again can help (network, 5xx, rate limits). A refused token marks the
#   connection invalid and alerts the admins.
#
# The row is claimed first (pending/failed -> sending in one UPDATE), so two
# jobs never send the same event at the same time.
class MetaCapi::Sender
  Outcome = Struct.new(:state, :retry, keyword_init: true)

  DATASET_NOT_LINKED_SUBCODE = 2_804_132
  REFUSED_TOKEN_STATUSES = %w[invalid missing_permission].freeze
  CLAIMABLE_STATUSES = %w[pending failed].freeze

  def initialize(event)
    @event = event
  end

  def perform
    return Outcome.new(state: :busy, retry: false) unless claim

    reason = skip_reason
    return finish(:skipped, skip_reason: reason) if reason
    return finish(:expired) if @event.too_old?

    deliver
  end

  private

  def claim
    claimed = CrmConversionEvent.where(id: @event.id, status: CLAIMABLE_STATUSES)
                                .update_all(status: 'sending', updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
    @event.reload if claimed.positive?
    claimed.positive?
  end

  def skip_reason
    return 'invalid_event' unless MetaCapi::Events.valid?(@event.meta_event)

    connection_skip_reason || inbox_skip_reason || event_skip_reason
  end

  def connection_skip_reason
    return 'module_off' unless MetaCapi::Gate.module_on?(@event.account)
    return 'disabled' unless connection&.enabled?
    return 'no_token' if !connection.token_configured? || REFUSED_TOKEN_STATUSES.include?(connection.token_status)

    'consent' unless connection.terms_accepted?
  end

  def inbox_skip_reason
    return 'no_dataset' if @event.inbox.nil?

    reason = CrmMetaDataset.unsupported_reason(@event.inbox)
    return reason == 'waha_unsupported' ? reason : 'inbox_unsupported' if reason

    'no_dataset' unless dataset&.enabled? && dataset.dataset_id.present?
  end

  def event_skip_reason
    return 'no_click' if @event.ctwa_clid.blank?

    'no_value' if @event.meta_event == 'Purchase' && @event.value.blank?
  end

  def deliver
    payload = MetaCapi::PayloadBuilder.new(event: @event, connection: connection, waba_id: dataset.waba_id).build
    test_code = connection.test_code_for_sending
    started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    @event.increment!(:attempts) # rubocop:disable Rails/SkipsModelValidations
    result = MetaCapi::Client.new(connection.access_token).send_events(dataset.dataset_id, [payload], test_event_code: test_code)
    MetaCapi::SendAudit.new(event: @event, dataset_id: dataset.dataset_id).record(payload, test_code, result, started_at)
    result.ok ? finish_sent(result, test_code) : finish_failed(result)
  end

  def finish_sent(result, test_code)
    finish(:sent, sent_at: Time.current, http_status: result.status, fbtrace_id: result.fbtrace_id&.first(64), test: test_code.present?)
    MetaCapi::Alert.resolve(connection)
    Outcome.new(state: :sent, retry: false)
  end

  def finish_failed(result)
    retry_later = result.retryable? && !result.token_refused?
    message = MetaCapi::Alert.in_account_locale(@event.account) { failure_message(result) }
    finish(:failed, retryable: retry_later, http_status: result.status, error_code: result.error_code,
                    error_subcode: result.error_subcode, error_message: message, fbtrace_id: result.fbtrace_id&.first(64))
    alert_failure(result, message) unless retry_later
    Outcome.new(state: :failed, retry: retry_later)
  end

  def alert_failure(result, message)
    if result.token_refused?
      connection.record_token_check(status: 'invalid', error: message)
      MetaCapi::Alert.notify(connection, 'token_invalid', message)
    else
      MetaCapi::Alert.notify(connection, 'send_failed', message)
    end
  end

  def failure_message(result)
    return CrmMetaConnection.error_text(:meta_unreachable) if result.network_error?
    return CrmMetaConnection.error_text(:dataset_not_linked) if result.error_subcode == DATASET_NOT_LINKED_SUBCODE

    (result.error_message.presence || "HTTP #{result.status}").truncate(255)
  end

  # Every outcome writes the whole delivery state, so an old error never stays next to a new status.
  def finish(state, **attributes)
    defaults = { skip_reason: nil, retryable: false, http_status: nil, error_code: nil, error_subcode: nil,
                 error_message: nil, fbtrace_id: nil }
    @event.update!(defaults.merge(attributes).merge(status: state.to_s))
    Outcome.new(state: state, retry: false)
  end

  def connection
    return @connection if defined?(@connection)

    @connection = CrmMetaConnection.find_by(account_id: @event.account_id)
  end

  def dataset
    return @dataset if defined?(@dataset)

    @dataset = CrmMetaDataset.find_by(account_id: @event.account_id, inbox_id: @event.inbox_id)
  end
end

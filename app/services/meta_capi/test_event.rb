# The "Send test event" button. Sends one LeadSubmitted with a made-up click
# id (TEST-...) and the account's test_event_code, so it shows in Events
# Manager > Test events. Meta keeps test events for measurement too, so the
# test never carries a real contact or a real click.
class MetaCapi::TestEvent
  Outcome = Struct.new(:ok, :message, :fbtrace_id, keyword_init: true)

  def initialize(connection:, dataset:)
    @connection = connection
    @dataset = dataset
  end

  def perform
    error = precondition_error
    return finish(Outcome.new(ok: false, message: error)) if error

    result = MetaCapi::Client.new(@connection.access_token)
                             .send_events(@dataset.dataset_id, [payload], test_event_code: @connection.test_event_code)
    finish(outcome_for(result))
  end

  def payload
    {
      event_name: 'LeadSubmitted',
      event_time: Time.current.to_i,
      event_id: "cw-#{@connection.account_id}-test-#{SecureRandom.hex(6)}",
      action_source: 'business_messaging',
      messaging_channel: 'whatsapp',
      user_data: { whatsapp_business_account_id: @dataset.waba_id, ctwa_clid: "TEST-#{SecureRandom.hex(12)}" }
    }
  end

  private

  def precondition_error
    return CrmMetaConnection.error_text(:module_off) unless MetaCapi::Gate.module_on?(@connection.account)
    return CrmMetaConnection.error_text(:token_required) unless @connection.token_configured?
    return CrmMetaConnection.error_text(:terms_required) unless @connection.terms_accepted?
    return CrmMetaConnection.error_text(:test_code_required) if @connection.test_event_code.blank?

    reason = @dataset.unsupported_reason
    return CrmMetaConnection.error_text("inbox_#{reason}") if reason
    return CrmMetaConnection.error_text(:dataset_required) if @dataset.dataset_id.blank?

    nil
  end

  def outcome_for(result)
    return Outcome.new(ok: true, message: I18n.t('meta_capi.test_sent'), fbtrace_id: result.fbtrace_id) if result.ok
    return Outcome.new(ok: false, message: CrmMetaConnection.error_text(:meta_unreachable)) if result.network_error?
    return Outcome.new(ok: false, message: CrmMetaConnection.error_text(:dataset_not_linked)) if result.error_subcode == 2_804_132

    Outcome.new(ok: false, message: result.error_message.presence || "HTTP #{result.status}", fbtrace_id: result.fbtrace_id)
  end

  def finish(outcome)
    @connection.record_test(passed: outcome.ok, message: outcome.message) if @connection.persisted?
    outcome
  end
end

# Builds the Conversions API event of one crm_conversion_events row, in the
# Business Messaging format (Meta docs read on 17/12/2026):
# action_source business_messaging, messaging_channel whatsapp, and in
# user_data the WhatsApp Business Account id plus the ad click id (ctwa_clid).
# Only what the data terms list goes out: click id, WABA, event, time and,
# when there is one, the sale value. No phone, e-mail or name.
class MetaCapi::PayloadBuilder
  def initialize(event:, connection:, waba_id:)
    @event = event
    @connection = connection
    @waba_id = waba_id
  end

  def build
    payload = {
      event_name: @event.meta_event,
      event_time: @event.event_time.to_i,
      event_id: @event.event_id,
      action_source: 'business_messaging',
      messaging_channel: 'whatsapp',
      user_data: { whatsapp_business_account_id: @waba_id.to_s, ctwa_clid: @event.ctwa_clid }
    }
    payload[:custom_data] = custom_data if @event.value.present?
    payload.merge!(limited_data_use) if @connection.ldu_enabled?
    payload
  end

  private

  def custom_data
    { value: @event.value.to_f, currency: (@event.currency.presence || @connection.currency).to_s.upcase }
  end

  # Limited Data Use, with the location left to Meta (country 0, state 0).
  def limited_data_use
    { data_processing_options: ['LDU'], data_processing_options_country: 0, data_processing_options_state: 0 }
  end
end

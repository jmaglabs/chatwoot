# The per-number URL (/webhooks/whatsapp/:phone_number) now serves only 360dialog inboxes (JMAG Labs fork).
# WhatsApp Cloud numbers use the single URL /webhooks/whatsapp (Webhooks::WhatsappUnifiedController), so
# Meta's verification and every event that is not for a 360dialog inbox get 410 Gone here.
class Webhooks::WhatsappController < ActionController::API
  include MetaTokenVerifyConcern

  LOG_TAG = '[WHATSAPP_PER_NUMBER_WEBHOOK]'.freeze

  before_action :reject_waha_channel!, only: :process_payload
  before_action :reject_unless_360dialog!, only: :process_payload
  before_action :verify_webhook_token!, only: :process_payload

  def verify
    gone('verification')
  end

  def process_payload
    if inactive_whatsapp_number?
      Rails.logger.warn("Rejected webhook for inactive WhatsApp number: #{params[:phone_number]}")
      render json: { error: 'Inactive WhatsApp number' }, status: :unprocessable_entity
      return
    end

    return head :ok if tracking_events_only?

    Webhooks::WhatsappEventsJob.perform_later(meta_payload.merge(phone_number: params[:phone_number]))
    head :ok
  end

  private

  # The log line carries no number, token or payload.
  def gone(kind)
    Rails.logger.info("#{LOG_TAG} #{kind} refused with 410: use /webhooks/whatsapp")
    render status: :gone, json: { error: 'This URL is gone; use /webhooks/whatsapp' }
  end

  # WhatsApp Web inboxes (WAHA, Evolution API, Uazapi, Z-API) receive events only on their own webhook URLs.
  def reject_waha_channel!
    head :not_found if whatsapp_channel&.whatsapp_web?
  end

  def reject_unless_360dialog!
    gone('event') unless whatsapp_channel&.provider == 'default'
  end

  def tracking_events_only?
    return false unless meta_payload[:object] == 'whatsapp_business_account'

    changes = meta_payload.fetch(:entry, []).flat_map { |entry| entry.fetch(:changes, []) }
    changes.present? && changes.all? { |change| change[:field] == 'tracking_events' }
  end

  def whatsapp_channel
    @whatsapp_channel ||= whatsapp_business_payload_channel || Channel::Whatsapp.find_by(phone_number: params[:phone_number])
  end

  def verify_webhook_token!
    expected_token = whatsapp_channel.provider_config['webhook_token']
    if expected_token.blank?
      Rails.logger.warn("[WHATSAPP] Accepted webhook without a webhook token for channel #{whatsapp_channel.id}")
      return
    end

    return if ActiveSupport::SecurityUtils.secure_compare(params[:webhook_token].to_s, expected_token)

    InboundWebhooks::Reason.note(request.env, 'unauthorized')
    head :unauthorized
  end

  def whatsapp_business_payload_channel
    return unless meta_payload[:object] == 'whatsapp_business_account'

    metadata = meta_payload.dig(:entry, 0, :changes, 0, :value, :metadata)
    return if metadata.blank?

    Whatsapp::WebhookChannelFinderService.new(
      display_phone_number: metadata[:display_phone_number],
      phone_number_id: metadata[:phone_number_id]
    ).perform
  end

  def inactive_whatsapp_number?
    phone_number = params[:phone_number]
    return false if phone_number.blank?

    inactive_numbers = GlobalConfig.get_value('INACTIVE_WHATSAPP_NUMBERS').to_s
    return false if inactive_numbers.blank?

    inactive_numbers_array = inactive_numbers.split(',').map(&:strip)
    inactive_numbers_array.include?(phone_number)
  end
end

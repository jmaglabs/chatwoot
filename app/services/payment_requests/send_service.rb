# "Solicitar pagamento" (manual) in a conversation: the agent types the amount,
# a description and at least one payment method made elsewhere (PIX copia e
# cola, boleto digitable line or payment link). No charge is linked, so there is
# no automatic payment confirmation.
#
# The request is stored in content_attributes.payment_request of a normal
# outgoing message and goes out through the usual SendReplyJob:
# - WhatsApp Cloud API: interactive order_details message (review_and_pay),
#   built by Whatsapp::PaymentRequests::OrderDetailsPayload;
# - any other channel: the markdown text of PaymentRequests::TextFormatter.
class PaymentRequests::SendService
  class Error < StandardError; end

  MAX_AMOUNT_CENTS = 99_999_999_99
  MAX_DESCRIPTION = 300
  MAX_LINK = 2000
  # Bank boletos have 47 digits; utility and tax slips (arrecadação) have 48.
  BOLETO_FORMAT = /\A\d{47,48}\z/
  TIME_ZONE = 'America/Sao_Paulo'.freeze

  def initialize(conversation:, user:, params:)
    @conversation = conversation
    @user = user
    @params = params.to_h.with_indifferent_access
  end

  # Data the modal needs before sending: how it will be delivered and what blocks it.
  def self.status(conversation)
    new(conversation: conversation, user: nil, params: {}).status
  end

  def status
    { can_reply: @conversation.can_reply?, delivery: delivery, blocked_reason: brakes_blocked_reason,
      methods: settings.enabled_methods, button_label: settings.button_label }
  end

  def perform
    validate!
    attributes = payment_attributes
    Messages::MessageBuilder.new(@user, @conversation, {
                                   content: PaymentRequests::TextFormatter.new(attributes).content,
                                   content_attributes: { payment_request: attributes }
                                 }).perform
  end

  private

  def validate!
    raise_error('outside_window') unless @conversation.can_reply?
    reason = brakes_blocked_reason
    raise_error(reason) if reason
    validate_amount!
    validate_description!
    validate_due_date!
    validate_methods!
  end

  def validate_methods!
    validate_enabled_methods!
    validate_pix!
    raise_error('boleto_invalid') unless boleto_line.nil? || boleto_line.match?(BOLETO_FORMAT)
    raise_error('link_invalid') unless payment_link.nil? || https_link?(payment_link)
  end

  # Only the methods the account keeps on in its settings go out.
  def validate_enabled_methods!
    enabled = settings.enabled_methods
    raise_error('methods_off') if enabled.empty?
    filled = { 'pix' => pix_code, 'boleto' => boleto_line, 'link' => payment_link }.compact.keys
    raise_error('method_required', methods: method_names(enabled)) if filled.empty?
    raise_error('method_off', methods: method_names(filled - enabled)) if (filled - enabled).any?
  end

  def validate_amount!
    raise_error('amount_invalid') unless amount_cents.is_a?(Integer) && amount_cents.positive?
    raise_error('amount_too_high') if amount_cents > MAX_AMOUNT_CENTS
  end

  def validate_description!
    raise_error('description_required') if description.blank?
    raise_error('description_too_long', max: MAX_DESCRIPTION) if description.length > MAX_DESCRIPTION
  end

  def validate_due_date!
    return if @params[:due_date].blank?

    raise_error('due_date_invalid') if due_date.nil?
    raise_error('due_date_past') if due_date < Time.current.in_time_zone(TIME_ZONE).to_date
  end

  def validate_pix!
    return if pix_code.blank?

    raise_error('pix_invalid') unless pix.valid?
    return unless delivery == 'whatsapp_cloud'

    # Meta asks for the PIX key and its type; dynamic codes do not carry the key.
    raise_error('pix_key_required') if pix_key.blank?
    raise_error('pix_key_invalid') if PaymentRequests::PixCode.key_type_for(pix_key).nil?
  end

  def payment_attributes
    {
      amount_cents: amount_cents, currency: 'BRL', description: description,
      due_date: due_date&.iso8601, **pix_attributes, boleto_line: boleto_line, payment_link: payment_link,
      reference_id: reference_id, via: delivery == 'whatsapp_cloud' ? 'interactive' : 'text',
      requested_by: requested_by, requested_at: Time.current.iso8601, **settings.snapshot
    }.compact
  end

  def pix_attributes
    return {} if pix_code.blank?

    { pix_code: pix_code, pix_key: pix_key, pix_key_type: PaymentRequests::PixCode.key_type_for(pix_key),
      pix_merchant_name: pix.merchant_name }
  end

  def settings
    @settings ||= PaymentRequests::Settings.new(@conversation.account)
  end

  def method_names(names)
    connector = I18n.t('payment_requests.methods.or')
    names.map { |name| I18n.t("payment_requests.methods.#{name}") }
         .to_sentence(two_words_connector: connector, last_word_connector: connector)
  end

  def requested_by
    return if @user.blank?

    { id: @user.id, type: @user.class.name, name: @user.try(:available_name) || @user.try(:name) }.compact
  end

  def delivery
    channel = @conversation.inbox.channel
    return 'whatsapp_cloud' if channel.is_a?(Channel::Whatsapp) && channel.provider == 'whatsapp_cloud'

    'text'
  end

  # "Freios de envio": emergency pause of the account and sending hours of the inbox.
  # The blacklist comes first: no pause or schedule makes it go out later.
  def brakes_blocked_reason
    return ContactBlacklist::CODE if ContactBlacklist.blocked?(@conversation.contact)
    return 'account_paused' if CrmSendSetting.paused?(@conversation.account_id)

    guard = @conversation.inbox.crm_send_guard
    return if guard.blank? || !guard.enabled?

    'outside_hours' unless Crm::Outbound::Scheduler.new(guard).window_open?(Time.current)
  end

  # Unique per message for Meta: letters, digits, "_", "-" and "." up to 60 characters.
  def reference_id
    "cw-#{@conversation.account_id}-#{@conversation.display_id}-#{SecureRandom.alphanumeric(10)}"
  end

  def amount_cents
    @amount_cents ||= begin
      value = @params[:amount_cents]
      value = value.to_s.strip
      value.match?(/\A\d{1,13}\z/) ? value.to_i : nil
    end
  end

  def description
    @description ||= @params[:description].to_s.squish
  end

  def due_date
    return @due_date if defined?(@due_date)

    @due_date = begin
      Date.iso8601(@params[:due_date].to_s)
    rescue Date::Error
      nil
    end
  end

  def pix_code
    # Receiver names have spaces, so only line breaks of a wrapped paste go away.
    @pix_code ||= @params[:pix_code].to_s.delete("\r\n").strip.presence
  end

  def pix
    @pix ||= PaymentRequests::PixCode.new(pix_code)
  end

  def pix_key
    PaymentRequests::PixCode.normalize_key(@params[:pix_key]).presence || pix.key
  end

  def boleto_line
    @boleto_line ||= @params[:boleto_line].to_s.gsub(/[\s.\-]/, '').presence
  end

  def payment_link
    @payment_link ||= @params[:payment_link].to_s.strip.presence
  end

  def https_link?(value)
    return false if value.length > MAX_LINK || value.match?(/\s/)

    uri = URI.parse(value)
    uri.is_a?(URI::HTTPS) && uri.host.present?
  rescue URI::InvalidURIError
    false
  end

  def raise_error(key, **)
    raise Error, I18n.t("payment_requests.errors.#{key}", **)
  end
end

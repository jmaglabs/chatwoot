# What an account chose for "Solicitar pagamento" (accounts.settings['payment_request'],
# Configurações > Solicitação de pagamento). Everything is optional: without a
# choice the default texts apply and every payment method is on.
# Only the choices that differ from the default are copied to each message
# (#snapshot), so a message keeps what was sent when the settings change later.
class PaymentRequests::Settings
  METHODS = %w[pix boleto link].freeze
  # Where the description of the charge goes in the message text.
  DESCRIPTION_TOKEN = '{descricao}'.freeze
  MAX_LABEL = 40
  # Leaves room for the description and the due date in the 1024 characters of the
  # body of a WhatsApp interactive message (PaymentRequests::TextFormatter#body).
  MAX_MESSAGE = 600

  PERMITTED = [:button_label, :message, *METHODS.flat_map { |name| [:"#{name}_label", :"#{name}_enabled"] }].freeze

  LABEL_SCHEMA = { 'type': %w[string null], 'maxLength': MAX_LABEL }.freeze
  SCHEMA = {
    'type': %w[object null],
    'properties': {
      'button_label': LABEL_SCHEMA,
      'message': { 'type': %w[string null], 'maxLength': MAX_MESSAGE, 'pattern': '^\s*$|\{descricao\}' },
      'pix_label': LABEL_SCHEMA, 'boleto_label': LABEL_SCHEMA, 'link_label': LABEL_SCHEMA,
      'pix_enabled': { 'type': %w[boolean null] },
      'boleto_enabled': { 'type': %w[boolean null] },
      'link_enabled': { 'type': %w[boolean null] }
    },
    'additionalProperties': false
  }.freeze

  def initialize(account)
    @values = (account.settings || {})['payment_request'] || {}
  end

  def enabled_methods
    METHODS.reject { |name| @values["#{name}_enabled"] == false }
  end

  def button_label
    text('button_label')
  end

  def snapshot
    labels = METHODS.index_with { |name| text("#{name}_label") }.compact
    { message_template: text('message'), labels: labels.presence }.compact
  end

  private

  def text(key)
    @values[key].to_s.strip.presence
  end
end

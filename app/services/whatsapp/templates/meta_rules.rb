# What Meta accepts in a message template (JMAG Labs fork). The screen has the same numbers in templateForm.js.
# https://developers.facebook.com/documentation/business-messaging/whatsapp/templates/components
module Whatsapp::Templates::MetaRules
  NAME_PATTERN = /\A[a-z0-9_]+\z/
  LANGUAGE_PATTERN = /\A[a-z]{2,3}(_[A-Z]{2})?\z/
  CATEGORIES = %w[MARKETING UTILITY AUTHENTICATION].freeze
  HEADER_FORMATS = %w[NONE TEXT IMAGE VIDEO DOCUMENT].freeze
  MEDIA_FORMATS = %w[IMAGE VIDEO DOCUMENT].freeze
  BUTTON_TYPES = %w[QUICK_REPLY URL PHONE_NUMBER COPY_CODE].freeze
  VARIABLE = /\{\{([^{}]*)\}\}/
  ADJACENT_VARIABLES = /\}\}\s*\{\{/
  # Meta refuses a body that starts or ends with a variable.
  EDGE_VARIABLE = /\A\{\{[^{}]*\}\}|\{\{[^{}]*\}\}\z/
  PHONE_PATTERN = /\A\+?\d{6,20}\z/
  URL_PATTERN = %r{\Ahttps?://[^\s]+\z}

  LIMITS = {
    name: 512, header_text: 60, body: 1024, footer: 60, button_text: 40, url: 2000, copy_code: 20,
    buttons: 10, quick_reply: 10, url_buttons: 2, phone_buttons: 1, copy_code_buttons: 1, sample: 200
  }.freeze
  CODE_EXPIRATION = (1..90)
end

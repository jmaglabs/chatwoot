# Whether the "Novo modelo" form shows every part of a template (JMAG Labs fork; same rule as isSupportedTemplate in
# templateForm.js). Editing sends the whole template again, so a part the form does not have would be lost: Flows,
# catalogs, carousels, offers, locations and named variables are edited at Meta.
module Whatsapp::Templates::FormSupport
  COMPONENTS = %w[HEADER BODY FOOTER BUTTONS CALL_PERMISSION_REQUEST].freeze

  module_function

  def covers?(template)
    components = Array(template['components']).grep(Hash)
    return false if components.empty? || template['parameter_format'].to_s.casecmp?('NAMED')

    components.all? { |component| covers_component?(component, authentication: template['category'].to_s.casecmp?('AUTHENTICATION')) }
  end

  def covers_component?(component, authentication:)
    case component['type'].to_s.upcase
    when 'HEADER' then Whatsapp::Templates::MetaRules::HEADER_FORMATS.include?(component['format'].to_s.upcase)
    when 'BUTTONS' then Array(component['buttons']).grep(Hash).all? { |button| covers_button?(button, authentication: authentication) }
    else COMPONENTS.include?(component['type'].to_s.upcase)
    end
  end

  # Meta turns the copy code button of an authentication template into a link button after it is created.
  def covers_button?(button, authentication:)
    type = button['type'].to_s.upcase
    return Whatsapp::Templates::MetaRules::BUTTON_TYPES.include?(type) unless authentication

    (type == 'OTP' && button['otp_type'].to_s.casecmp?('COPY_CODE')) || (type == 'URL' && button['url'].to_s.include?('otp_type=COPY_CODE'))
  end
end

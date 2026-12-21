# Approved WhatsApp templates with Meta's call permission request button (JMAG Labs fork).
#
# Outside the 24 hour window, a call permission request can only go as a template (Marketing or Utility) that has the
# `call_permission_request` component. An administrator creates it in Settings › WhatsApp templates (or in WhatsApp Manager).
# Sending it is a normal template message: the button is part of the template, the send carries only body variables.
# https://developers.facebook.com/docs/whatsapp/cloud-api/calling/user-call-permissions
module Whatsapp::VoiceCalls::PermissionTemplates
  COMPONENT = 'call_permission_request'.freeze
  VARIABLE = /\{\{\s*(\w+)\s*\}\}/

  def self.list(channel)
    Array(channel.message_templates).filter_map { |template| entry(template) if template.is_a?(Hash) }
  end

  def self.find(channel, name, language)
    list(channel).find { |template| template[:name] == name.to_s && template[:language].to_s.casecmp?(language.to_s) }
  end

  def self.render(text, values)
    text.to_s.gsub(VARIABLE) { values[Regexp.last_match(1)].presence || Regexp.last_match(0) }
  end

  # Only templates we can send from the panel: approved, with the button, and with at most body text variables.
  def self.entry(template)
    return unless template['status'].to_s.casecmp?('approved')

    components = Array(template['components'])
    return unless components.any? { |component| component['type'].to_s.casecmp?(COMPONENT) }
    return unless sendable_header?(component(components, 'header'))

    body = component(components, 'body')&.dig('text').to_s
    { name: template['name'], language: template['language'], category: template['category'].to_s.downcase.presence,
      body: body, variables: body.scan(VARIABLE).flatten.uniq }
  end

  def self.sendable_header?(header)
    header.blank? || (header['format'].to_s.casecmp?('text') && header['text'].to_s.exclude?('{{'))
  end

  def self.component(components, type)
    components.find { |component| component['type'].to_s.casecmp?(type) }
  end

  private_class_method :entry, :sendable_header?, :component
end

#!/usr/bin/env ruby
# frozen_string_literal: true

# Escolhe os testes ligados aos arquivos alterados (usado pelo .github/workflows/ci.yml).
#
# Uso: git diff --name-only BASE HEAD | ruby .github/ci/changed_specs.rb backend|frontend
#
# backend: specs RSpec de app/, lib/ e views, mais os specs alterados.
# frontend: specs Vitest vizinhos dos arquivos de app/javascript, mais os specs alterados.
# Só imprime arquivos que existem.

mode = ARGV.fetch(0, 'backend')
changed = $stdin.read.split("\n").map(&:strip).reject(&:empty?).uniq
found = Set.new

add = ->(path) { found << path if File.file?(path) }

# Ver a regra em `backend`. O primeiro spec roda os exemplos de spec/models/concerns/liquidable_shared.rb.
MESSAGE_TEXT_FILES = %r{\A(?:app/models/concerns/(?:liquidable|machine_written_text|message_template_preview)|
                           spec/models/concerns/liquidable_shared|
                           app/builders/messages/message_builder|
                           app/services/whatsapp/(?:template_content_renderer|template_preview|populate_template_parameters)_service
                       )\.rb\z}x
MESSAGE_TEXT_SPECS = %w[
  spec/models/message_spec.rb
  spec/models/concerns/message_template_preview_spec.rb
  spec/builders/messages/message_builder_spec.rb
  spec/controllers/api/v1/accounts/conversations/messages_controller_spec.rb
  spec/controllers/api/v1/accounts/conversations_controller_spec.rb
  spec/jobs/crm/outbound_delivery_job_spec.rb
  spec/lib/integrations/dialogflow/processor_service_spec.rb
  spec/services/automation_rules/action_service_spec.rb
  spec/services/crm/ai_reply_text_spec.rb
  spec/services/crm/ai_team/qualifier/first_contact_spec.rb
  spec/services/crm/chatbots/media_spec.rb
  spec/services/crm/outbound_spec.rb
  spec/services/whatsapp/send_on_whatsapp_service_spec.rb
  spec/services/whatsapp/template_content_renderer_service_spec.rb
  spec/services/whatsapp/voice_calls/outbound_spec.rb
].freeze

backend = lambda do |path|
  add.call('spec/migrations/create_conversation_reminders_spec.rb') if path == 'db/schema.rb' || path.end_with?('_create_conversation_reminders.rb')

  # Toda tabela ligada a uma pessoa diz o que a LGPD faz com ela.
  Dir.glob('spec/services/{lgpd,data_exports/person}/coverage_spec.rb').each { |spec| add.call(spec) } if path == 'db/schema.rb'

  # Toda mensagem do CRM sai por aqui: follow-ups, campanhas e casos dependem destes arquivos.
  if path.start_with?('app/services/crm/outbound') || path == 'app/jobs/crm/outbound_delivery_job.rb'
    Dir.glob('spec/{services,jobs}/crm/{outbound*_spec.rb,{outbound,send_stop,followups,campaigns}/**/*_spec.rb}').each { |spec| add.call(spec) }
  end

  # O texto de toda mensagem passa por aqui (variáveis, modelo de WhatsApp e sua cópia, texto escrito por
  # máquina): pessoa, automação, chatbot, fila do CRM, robô e IA dependem destes arquivos.
  MESSAGE_TEXT_SPECS.each { |spec| add.call(spec) } if path.match?(MESSAGE_TEXT_FILES)

  # Toda rota tem de estar na referência da API (/api-reference) ou registrada com o motivo.
  if path.match?(%r{\A(swagger/|config/routes\.rb|app/controllers/|app/policies/|app/services/api_reference/|lib/tasks/swagger\.rake)})
    Dir.glob('spec/{swagger/*,controllers/api_reference_controller}_spec.rb').each { |spec| add.call(spec) }
  end

  if path.start_with?('spec/') && path.end_with?('_spec.rb')
    add.call(path)
  elsif path.start_with?('app/') && path.end_with?('.rb') && !path.start_with?('app/javascript/')
    rel = path.delete_prefix('app/').delete_suffix('.rb')
    add.call("spec/#{rel}_spec.rb")
    if rel.start_with?('controllers/')
      ctrl = rel.delete_prefix('controllers/')
      add.call("spec/requests/#{ctrl}_spec.rb")
      add.call("spec/requests/#{ctrl.delete_suffix('_controller')}_spec.rb")
    end
  elsif path.start_with?('lib/') && path.end_with?('.rb', '.rake')
    rel = path.delete_prefix('lib/').sub(/\.(rb|rake)\z/, '')
    add.call("spec/lib/#{rel}_spec.rb")
  elsif path.start_with?('app/views/') && path.end_with?('.jbuilder', '.erb')
    dir = File.dirname(path.delete_prefix('app/views/'))
    add.call("spec/controllers/#{dir}_controller_spec.rb")
    add.call("spec/requests/#{dir}_controller_spec.rb")
    add.call("spec/requests/#{dir}_spec.rb")
  end
end

frontend = lambda do |path|
  return unless path.start_with?('app/javascript/')
  return unless path.match?(/\.(js|vue|ts)\z/)

  if path.match?(/\.(spec|test)\.(js|ts)\z/)
    add.call(path)
    return
  end

  dir = File.dirname(path)
  name = File.basename(path).sub(/\.(js|vue|ts)\z/, '')
  %w[js ts].each do |ext|
    add.call("#{dir}/#{name}.spec.#{ext}")
    add.call("#{dir}/specs/#{name}.spec.#{ext}")
    add.call("#{dir}/spec/#{name}.spec.#{ext}")
  end
  Dir.glob("#{dir}/{specs,spec}/#{name}/**/*.spec.{js,ts}").each { |spec| add.call(spec) }
end

changed.each { |path| mode == 'frontend' ? frontend.call(path) : backend.call(path) }
puts found.to_a.sort

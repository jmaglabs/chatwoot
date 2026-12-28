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

backend = lambda do |path|
  add.call('spec/migrations/create_conversation_reminders_spec.rb') if path == 'db/schema.rb' || path.end_with?('_create_conversation_reminders.rb')

  # Toda tabela ligada a uma pessoa diz o que a LGPD faz com ela.
  Dir.glob('spec/services/{lgpd,data_exports/person}/coverage_spec.rb').each { |spec| add.call(spec) } if path == 'db/schema.rb'

  # Toda mensagem do CRM sai por aqui: follow-ups, campanhas e casos dependem destes arquivos.
  if path.start_with?('app/services/crm/outbound') || path == 'app/jobs/crm/outbound_delivery_job.rb'
    Dir.glob('spec/{services,jobs}/crm/{outbound*_spec.rb,{outbound,send_stop,followups,campaigns}/**/*_spec.rb}').each { |spec| add.call(spec) }
  end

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

# Registros de auditoria que não nascem de um callback de modelo:
# entrada no painel e exclusão de conversa (feita em job, fora da requisição).
class AuditLogs::Recorder
  class << self
    # Um registro por conta do usuário, para cada administrador ver só a sua conta.
    def sign_in(user, request)
      user.account_users.pluck(:account_id).each do |account_id|
        write(user, account_id: account_id, user: user, action: 'sign_in',
                    audited_changes: {}, remote_address: request&.remote_ip, request_uuid: request&.uuid)
      end
    end

    def conversation_deleted(conversation, user, ip)
      write(conversation, account_id: conversation.account_id, user: user, action: 'destroy',
                          audited_changes: { 'display_id' => conversation.display_id, 'inbox_id' => conversation.inbox_id },
                          remote_address: ip)
    end

    # Mensagem excluída por alguém: só a conversa e se era nota interna, nunca o texto.
    def message_deleted(message, user, ip)
      changes = { 'display_id' => message.conversation.display_id, 'private' => message.private? }
      write(message, account_id: message.account_id, user: user, action: 'destroy', audited_changes: changes, remote_address: ip)
    end

    # Comentário das redes sociais ocultado (hide), mostrado de novo (unhide) ou excluído (destroy).
    # Só a conexão, nunca o texto nem quem escreveu.
    def comment_moderated(comment, user, ip, action:)
      write(comment, account_id: comment.account_id, user: user, action: action, audited_changes: { 'inbox_id' => comment.inbox_id },
                     remote_address: ip)
    end

    # Modelo de mensagem do WhatsApp criado, alterado ou excluído na Meta (create, update, destroy): fica na conexão,
    # porque o modelo não tem registro próprio aqui.
    def whatsapp_template(inbox, user, ip, action:, template:)
      changes = { 'template_name' => template&.dig('name'), 'language' => template&.dig('language') }.compact
      write(inbox, account_id: inbox.account_id, user: user, action: "template_#{action}", audited_changes: changes, remote_address: ip)
    end

    # Horário de atendimento de uma conexão: um registro só para a semana.
    def working_hours(inbox, user, ip)
      write(inbox, account_id: inbox.account_id, user: user, action: 'update', audited_changes: { 'fields' => ['working_hours'] },
                   remote_address: ip)
    end

    # O que uma pessoa criou, alterou ou excluiu num cadastro (LogsActivity).
    def activity(record, person, action:, changes:)
      write(record, account_id: record.is_a?(Account) ? record.id : record.account_id, user: person, action: action, audited_changes: changes,
                    remote_address: Audited.store[:current_remote_address])
    end

    # Quem está fazendo a alteração agora: a pessoa do job (with_actor) ou da requisição; nil quando não é uma pessoa.
    def person
      person = Audited.store[:audited_user] || Audited.store[:current_user]&.call
      person if person.is_a?(User)
    end

    # Exportar conversa (PDF): pedido (export_pdf) e download (export_download).
    def conversation_export(export, user, ip, action:)
      changes = { 'display_id' => export.conversation.display_id, 'export_id' => export.id,
                  'include_private' => export.include_private?, 'since' => export.options['since'],
                  'until' => export.options['until'], 'file_sha256' => export.file_sha256 }.compact
      write(export.conversation, account_id: export.account_id, user: user, action: action, audited_changes: changes,
                                 remote_address: ip)
    end

    # Dados de uma pessoa (LGPD): pedido (person_export) e download (person_export_download).
    # Só o ID do contato e o número da exportação, nunca o nome, o telefone ou o e-mail.
    def person_export(export, user, ip, action:)
      contact = Contact.new(id: export.export_options['contact_id'])
      write(contact, account_id: export.account_id, user: user, action: action,
                     audited_changes: { 'export_id' => export.id, 'include_internal' => export.export_options['include_internal'] },
                     remote_address: ip)
    end

    # Contato anonimizado (LGPD): quem pediu (ou a retenção automática), o motivo e as quantidades.
    # Nunca o nome, o telefone ou o e-mail antigos.
    def contact_anonymized(anonymization, ip)
      contact = Contact.new(id: anonymization.contact_id)
      write(contact, account_id: anonymization.account_id, user: anonymization.requested_by, action: 'anonymize',
                     comment: anonymization.reason, remote_address: ip,
                     audited_changes: { 'source' => anonymization.source, 'anonymization_id' => anonymization.id,
                                        'counts' => anonymization.counts })
    end

    # Contato colocado na blacklist (blacklist_add) ou tirado dela (blacklist_remove). Só o ID, sem o motivo;
    # contact_id é nil quando o contato já foi apagado.
    def contact_blacklist(contact_id, account, user, ip, action:)
      write(Contact.new(id: contact_id), account_id: account.id, user: user, action: action, audited_changes: {}, remote_address: ip)
    end

    # IA bloqueada para o contato (ai_block) ou liberada de novo (ai_unblock). source: 'bulk' quando veio da ação
    # em massa da lista de contatos.
    def contact_ai_block(contact, user, ip, action:, source: nil)
      write(Contact.new(id: contact.id), account_id: contact.account_id, user: user, action: action,
                                         audited_changes: source ? { 'source' => source } : {}, remote_address: ip)
    end

    # Retenção automática (LGPD) ligada, desligada ou com outro prazo: changes = { 'enabled' => [antes, depois], 'months' => [...] }.
    def lgpd_retention(account, user, ip, changes)
      write(account, account_id: account.id, user: user, action: 'lgpd_retention', audited_changes: changes, remote_address: ip)
    end

    # Chamada de ferramenta pelo servidor MCP: quem (robô), o quê e em qual
    # conversa. Nunca guarda o conteúdo das mensagens nem os argumentos.
    def mcp_call(bot, tool:, success:, conversation_id: nil, ip: nil)
      changes = { 'bot_name' => bot.name, 'tool' => tool, 'ok' => success, 'conversation_id' => conversation_id }.compact
      write(bot, account_id: bot.account_id, user: nil, action: 'mcp_call', audited_changes: changes, remote_address: ip)
    end

    # Ferramenta de configuração dos agentes de IA chamada por uma IA externa: qual acesso, qual
    # ferramenta e em qual agente ou artigo. Nunca guarda o texto nem a chave.
    # target: agent_id, agent_name, article_id e version, o que houver.
    def mcp_ai_agents_call(access, tool:, success:, target: {}, ip: nil)
      changes = { 'access_name' => access.name, 'tool' => tool, 'ok' => success }.merge(target.stringify_keys).compact
      write(access, account_id: access.account_id, user: nil, action: 'mcp_call', audited_changes: changes, remote_address: ip)
    end

    # Segredo do WhatsApp revelado (olho ou Copiar) na configuração da caixa: guarda só qual campo, nunca o valor.
    def whatsapp_secret_revealed(inbox, user, field, ip)
      write(inbox, account_id: inbox.account_id, user: user, action: 'secret_revealed',
                   audited_changes: { 'field' => field }, remote_address: ip)
    end

    # Módulos da conta ligados ou desligados pelo super admin (Super Admin > conta > Módulos).
    # O nome do super admin vai junto porque ele não está na lista de agentes da conta.
    def account_modules(account, super_admin, ip, before:, after:)
      changes = { 'modules' => [before, after], 'enabled' => after - before, 'disabled' => before - after,
                  'super_admin' => super_admin&.name }.compact
      write(account, account_id: account.id, user: super_admin, action: 'update', audited_changes: changes, remote_address: ip)
    end

    # Recursos padrão das contas novas (Super Admin > Configurações > Recursos padrão). Não pertence a
    # nenhuma conta, então não aparece na auditoria das contas: a própria página mostra o último.
    def new_account_modules(config, super_admin, ip, before:, after:)
      changes = { 'enabled' => after - before, 'disabled' => before - after, 'super_admin' => super_admin&.name }.compact
      write(config, account_id: nil, user: super_admin, action: 'update', audited_changes: changes, remote_address: ip)
    end

    # Janela de atendimento do WhatsApp (Super Admin > Configurações > Janela do WhatsApp). change: 'changes'
    # (lista de { 'setting', 'from', 'to' }) e 'restored'. Falha aqui desfaz a alteração: nada muda sem ficar no histórico.
    def whatsapp_service_window(config, super_admin, ip, change, reason)
      write!(config, account_id: nil, user: super_admin, action: 'update', comment: reason, remote_address: ip,
                     audited_changes: change.merge('super_admin' => super_admin&.name).compact)
    end

    # Alterações feitas dentro de um job ficam com o autor e o IP da requisição original.
    def with_actor(user, ip)
      store = Audited.store
      previous = store.slice(:audited_user, :current_remote_address)
      store[:audited_user] = user if user.is_a?(User)
      store[:current_remote_address] = ip if ip.present?
      yield
    ensure
      store.delete(:audited_user)
      store.delete(:current_remote_address)
      store.merge!(previous)
    end

    private

    def write(auditable, action:, **details)
      # Its own savepoint: a failure here never undoes the change of the person.
      Audited::Audit.transaction(requires_new: true) { write!(auditable, action: action, **details) }
    rescue StandardError => e
      Rails.logger.warn("Audit log not recorded (#{action}): #{e.class}")
    end

    # details: audited_changes, comment, remote_address e request_uuid
    # polymorphic_name: a SuperAdmin (STI of User) is stored as User, like the audited gem does.
    def write!(auditable, account_id:, user:, action:, **details)
      Audited::Audit.create!(
        auditable_type: auditable.class.polymorphic_name, auditable_id: auditable.id,
        associated_type: ('Account' if account_id), associated_id: account_id,
        user: user.is_a?(User) ? user : nil, action: action, **details
      )
    end
  end
end

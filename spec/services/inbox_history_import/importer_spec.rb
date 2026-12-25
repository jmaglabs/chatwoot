require 'rails_helper'

# Fictitious data only ("[TESTE]"): no real customer, number or message.
RSpec.describe InboxHistoryImport::Importer do
  let(:account) { create(:account) }
  let(:channel) do
    create(:channel_whatsapp, account: account, phone_number: '+552100000001', provider: 'whatsapp_cloud',
                              sync_templates: false, validate_provider_config: false)
  end
  let(:inbox) { channel.inbox }
  let!(:agent) { create(:user, account: account, email: 'atendente.teste@example.com', name: '[TESTE] Atendente') }
  let(:dir) { Pathname.new(Dir.mktmpdir) }
  let(:referral) do
    { 'source_url' => 'https://fb.me/teste', 'source_id' => '120000000000', 'source_type' => 'ad',
      'headline' => '[TESTE] Anúncio', 'body' => 'Texto do anúncio', 'media_type' => 'image', 'ctwa_clid' => 'clid-teste' }
  end
  let(:unmatched) { { 'tipo' => 'atendente', 'nome' => 'Fulano Sem Conta', 'email' => nil } }
  let(:messages) do
    [
      { 'id' => 'm1', 'wamid' => 'wamid.TESTE1', 'direcao' => 'entrada', 'privada' => false,
        'autor' => { 'tipo' => 'cliente', 'nome' => '[TESTE] Cliente' },
        'texto' => 'Olá, vim pelo anúncio', 'data' => '2026-12-01T10:00:00-03:00', 'tipo' => 'texto', 'referral' => referral, 'anexos' => [] },
      { 'id' => 'm2', 'wamid' => nil, 'direcao' => 'saida', 'privada' => false, 'autor' => { 'tipo' => 'sistema' }, 'tipo' => 'evento',
        'texto' => 'Conversa atribuída a Fulano Sem Conta', 'data' => '2026-12-01T10:01:00-03:00', 'anexos' => [] },
      { 'id' => 'm3', 'wamid' => 'wamid.TESTE3', 'direcao' => 'saida', 'privada' => false,
        'autor' => { 'tipo' => 'atendente', 'nome' => '[TESTE] Atendente', 'email' => 'Atendente.Teste@example.com' },
        'texto' => 'Bom dia! Segue a foto', 'data' => '2026-12-01T10:05:00-03:00', 'tipo' => 'imagem', 'entrega' => 'lida',
        'responde_a' => { 'id' => 'm1', 'wamid' => 'wamid.TESTE1' },
        'anexos' => [{ 'id' => 'a1', 'arquivo_id' => 'f1', 'nome' => 'foto.png', 'mime' => 'image/png', 'disponivel' => true,
                       'arquivo' => 'foto.png' }] },
      { 'id' => 'm4', 'wamid' => nil, 'direcao' => 'saida', 'privada' => true, 'autor' => unmatched, 'tipo' => 'texto',
        'texto' => 'Nota interna de teste', 'data' => '2026-12-01T10:06:00-03:00', 'anexos' => [] },
      { 'id' => 'm5', 'wamid' => 'wamid.TESTE5', 'direcao' => 'saida', 'privada' => false, 'autor' => { 'tipo' => 'automatico' },
        'texto' => nil, 'data' => '2026-12-02T09:00:00-03:00', 'tipo' => 'modelo', 'entrega' => 'entregue', 'anexos' => [],
        'modelo' => { 'nome' => 'retomar_contato', 'idioma' => 'pt_BR', 'texto_final' => 'Olá Cliente, podemos continuar?',
                      'parametros' => [{ 'componente' => 'body', 'tipo' => 'text', 'nome' => nil, 'valor' => 'Cliente' }] } },
      { 'id' => 'm6', 'wamid' => '', 'direcao' => 'entrada', 'privada' => false, 'autor' => { 'tipo' => 'cliente' }, 'tipo' => 'imagem',
        'texto' => nil, 'data' => '2026-12-02T09:30:00-03:00',
        'origem_chatwoot' => { 'caixa' => 48, 'conversa' => 700_001, 'mensagem' => 710_001 },
        'anexos' => [{ 'id' => 'a2', 'arquivo_id' => nil, 'nome' => 'perdida.jpg', 'mime' => 'image/jpeg', 'disponivel' => false,
                       'motivo' => 'nao_copiado_na_importacao' }] }
    ]
  end
  let(:conversations) do
    [{ 'id' => 'c1', 'situacao' => 'resolvida', 'atendente' => nil, 'resolvida_por' => unmatched,
       'etiquetas' => ['Anúncio', 'Filiação Teste'], 'criada_em' => '2026-12-01T10:00:00-03:00', 'criada_em_deduzida' => true,
       'ultima_atividade_em' => '2026-12-02T09:30:00-03:00', 'origem_chatwoot' => [{ 'caixa' => 48, 'conversa' => 700_001, 'contato' => 600_001 }],
       'contato' => { 'id' => 'k1', 'nome' => '[TESTE] Cliente', 'telefone' => '+5521987650001', 'telefone_valido' => true },
       'mensagens' => messages },
     { 'id' => 'c2', 'situacao' => 'adiada', 'atendente' => { 'nome' => '[TESTE] Atendente', 'email' => 'atendente.teste@example.com' },
       'etiquetas' => [], 'criada_em' => '2026-12-03T08:00:00-03:00', 'referral' => referral, 'origem_chatwoot' => [],
       'contato' => { 'id' => 'k2', 'nome' => '[TESTE] Outro', 'telefone' => '21 98765-0002', 'telefone_valido' => true },
       'mensagens' => [
         { 'id' => 'n1', 'wamid' => 'wamid.TESTE9', 'direcao' => 'entrada', 'privada' => false, 'texto' => 'Oi',
           'data' => '2026-12-03T08:00:00-03:00', 'anexos' => [] },
         # The same file again (arquivo_id f1), with no local copy: it can only come from the stored one.
         { 'id' => 'n2', 'wamid' => 'wamid.TESTE10', 'direcao' => 'saida', 'privada' => false,
           'autor' => { 'tipo' => 'atendente', 'email' => 'atendente.teste@example.com' }, 'tipo' => 'imagem', 'texto' => nil,
           'data' => '2026-12-03T08:02:00-03:00',
           'anexos' => [{ 'id' => 'a3', 'arquivo_id' => 'f1', 'nome' => 'foto.png', 'mime' => 'image/png', 'disponivel' => true }] }
       ] },
     { 'id' => 'c3', 'situacao' => 'resolvida', 'contato' => { 'id' => 'k3', 'nome' => '[TESTE] Sem telefone', 'telefone' => '123',
                                                               'telefone_valido' => false },
       'mensagens' => [{ 'id' => 'x1', 'direcao' => 'entrada', 'texto' => 'Oi', 'data' => '2026-12-04T08:00:00-03:00' }] }]
  end
  let(:file) do
    FileUtils.cp(Rails.root.join('spec/assets/avatar.png'), dir.join('foto.png'))
    dir.join('export.json').tap do |path|
      File.write(path, { numero: '+552100000001', totais: { conversas: 3, mensagens: 9 }, conversas: conversations }.to_json)
    end
  end
  let(:source) { InboxHistoryImport::Sources::JsonFile.new(file) }

  def import(batch: 'teste-1', **)
    described_class.new(account: account, inbox: inbox, source: source, batch: batch, **).perform
  end

  def counts
    [Conversation.count, Message.count, Contact.count, ContactInbox.count, Attachment.count, ActsAsTaggableOn::Tagging.count]
  end

  after { FileUtils.rm_rf(dir) }

  describe 'a full import' do
    let!(:stats) { import }
    let(:conversation) { inbox.conversations.find_by!(identifier: 'inbox_history_import:c1') }
    let(:imported) { conversation.messages.reorder(:created_at, :id).to_a }

    it 'counts what it wrote and leaves out the contact without a valid phone' do
      expect(stats).to include(conversations_seen: 3, conversations_created: 2, conversations_skipped_invalid_phone: 1,
                               contacts_created: 2, messages_created: 8, notes_created: 1, assignees_unmatched: 1,
                               activities_created: 1, messages_left_out: 1,
                               attachments_imported: 1, attachments_reused: 1, attachments_unavailable: 1, attachments_failed: 0,
                               conversations_failed: 0, open_in_source: 1)
      expect(inbox.conversations.find_by(identifier: 'inbox_history_import:c3')).to be_nil
    end

    it 'keeps the order and dates, and keeps the agent missing here only as an attribute, without a note' do
      expect(imported.map(&:content)).to eq([
                                              'Olá, vim pelo anúncio', 'Conversa atribuída a Fulano Sem Conta', 'Bom dia! Segue a foto',
                                              'Nota interna de teste', 'Olá Cliente, podemos continuar?',
                                              format(described_class::UNAVAILABLE_ATTACHMENT, name: 'perdida.jpg')
                                            ])
      expect(conversation.additional_attributes.dig('import', 'atendente_origem')).to eq('Fulano Sem Conta')
      expect(conversation.messages.where(private: true).pluck(:content)).to eq(['Nota interna de teste'])
      expect(imported.first.created_at).to eq(Time.zone.parse('2026-12-01T13:00:00Z'))
      expect(conversation.created_at).to eq(Time.zone.parse('2026-12-01T13:00:00Z'))
      expect(conversation.last_activity_at).to eq(Time.zone.parse('2026-12-02T12:30:00Z'))
    end

    it 'keeps the customer message with the ad and the WhatsApp id' do
      first = imported.first
      expect(first).to be_incoming
      expect(first.sender).to eq(conversation.contact)
      expect(first.content_attributes['referral']).to eq(referral)
      expect(first.source_id).to eq('wamid.TESTE1')
    end

    it 'counts each ad conversation on the ads page with the original date' do
      first = imported.first
      expect(CrmAdClick.find_by(message_id: first.id)).to have_attributes(contact_id: conversation.contact_id, clicked_at: first.created_at)
      expect(CrmAd.find_by(account_id: account.id, source_id: '120000000000').clicks_count).to eq(2)
      expect(stats).to include(ad_messages: 2, ad_clicks_created: 2, ads_created: 1, ad_failed: 0)
    end

    it 'writes events as activity and the agent reply with status, quote and file' do
      event = imported[1]
      photo = imported[2]
      expect(event).to be_activity
      expect(event.sender).to be_nil
      expect(photo.sender).to eq(agent)
      expect(photo.status).to eq('read')
      expect(photo.content_attributes['in_reply_to']).to eq(imported.first.id)
      expect(photo.attachments.first.file).to be_attached
      expect(photo.attachments.first.meta).to eq('import_external_id' => 'a1', 'import_file_id' => 'f1', 'import_origin' => 'exportacao')
    end

    it 'keeps notes, templates and the name of agents missing here' do
      note = imported[3]
      template = imported[4]
      expect(note.private).to be(true)
      expect(note.sender).to be_nil
      expect(note.additional_attributes.dig('import', 'author_name')).to eq('Fulano Sem Conta')
      expect(template).to be_outgoing
      expect(template.sender).to be_nil
      expect(template.status).to eq('delivered')
      expect(template.additional_attributes['template_params'])
        .to eq('name' => 'retomar_contato', 'language' => 'pt_BR', 'processed_params' => { 'body' => { '1' => 'Cliente' } })
    end

    it 'marks a file the source no longer has' do
      lost = imported.last
      expect(lost.source_id).to be_nil
      expect(lost.attachments).to be_empty
      expect(lost.additional_attributes['import']).to include(
        'kind' => 'imagem', 'origem_chatwoot' => { 'caixa' => 48, 'conversa' => 700_001, 'mensagem' => 710_001 },
        'unavailable_attachments' => [{ 'name' => 'perdida.jpg', 'reason' => 'nao_copiado_na_importacao' }]
      )
    end

    it 'resolves the conversation and keeps labels, contact and origin' do
      expect(conversation).to be_resolved
      expect(conversation.assignee).to be_nil
      expect(conversation.additional_attributes['import']).to include(
        'batch' => 'teste-1', 'original_status' => 'resolvida', 'created_at_guessed' => true,
        'origem_chatwoot' => [{ 'caixa' => 48, 'conversa' => 700_001, 'contato' => 600_001 }]
      )
      expect(conversation.label_list).to contain_exactly('anúncio', 'filiação-teste')
      expect(account.labels.pluck(:title)).to include('anúncio', 'filiação-teste')
      expect(conversation.contact.phone_number).to eq('+5521987650001')
      expect(conversation.contact_inbox.source_id).to eq('5521987650001')
    end

    it 'assigns the matching agent, puts the ad on the first message and stores a repeated file once' do
      second = inbox.conversations.find_by!(identifier: 'inbox_history_import:c2')
      expect(second.assignee).to eq(agent)
      expect(second).to be_resolved
      expect(second.contact.phone_number).to eq('+5521987650002')
      expect(second.messages.reorder(:id).first.content_attributes['referral']).to eq(referral)
      expect(second.messages.reorder(:id).last.attachments.first.file.blob).to eq(imported[2].attachments.first.file.blob)
    end
  end

  it 'keeps open and snoozed conversations as they were with OPEN_AS keep' do
    import(open_as: 'keep')

    expect(inbox.conversations.find_by!(identifier: 'inbox_history_import:c2')).to be_snoozed
  end

  it 'sends nothing: no job, event, webhook or outgoing request' do
    events = []
    allow(Rails.configuration.dispatcher).to receive(:dispatch) { |name, *| events << name }

    clear_enqueued_jobs
    import

    jobs = ActiveJob::Base.queue_adapter.enqueued_jobs.map { |job| job[:job].to_s }.uniq
    expect(jobs - %w[ActiveStorage::AnalyzeJob]).to be_empty
    # Only the agents' screen is told to reload the label list (new labels); nothing reaches customers.
    expect(events.uniq - [Events::Types::ACCOUNT_CACHE_INVALIDATED]).to be_empty
    expect(WebMock).not_to have_requested(:any, /.*/)
  end

  it 'writes nothing new when it runs twice' do
    import
    before = counts

    stats = import(batch: 'teste-2')

    expect(counts).to eq(before)
    expect(stats).to include(conversations_created: 0, conversations_unchanged: 2, messages_created: 0, attachments_skipped: 2,
                             attachments_imported: 0)
  end

  it 'reuses the contact saved without the ninth digit and joins the live conversation without repeating' do
    contact = create(:contact, account: account, phone_number: '+552187650001')
    contact_inbox = create(:contact_inbox, contact: contact, inbox: inbox, source_id: '552187650001')
    live = create(:conversation, account: account, inbox: inbox, contact: contact, contact_inbox: contact_inbox)
    create(:message, account: account, inbox: inbox, conversation: live, source_id: 'wamid.TESTE5', content: 'já veio pelo webhook')

    stats = import

    expect(stats).to include(contacts_reused: 1, contacts_created: 1, conversations_merged: 1, conversations_created: 1)
    expect(live.messages.where(source_id: 'wamid.TESTE5').count).to eq(1)
    expect(live.messages.count).to eq(6)
    expect(account.contacts.where(phone_number: ['+552187650001', '+5521987650001']).count).to eq(1)
    expect(inbox.conversations.find_by(identifier: 'inbox_history_import:c1')).to be_nil
  end

  it 'only counts in a dry run' do
    stats = nil

    expect { stats = import(dry_run: true) }.not_to(change { counts + [Label.count] })
    expect(stats).to include(conversations_created: 2, messages_created: 8, attachments_imported: 2, attachments_unavailable: 1,
                             contacts_created: 2, conversations_skipped_invalid_phone: 1, notes_created: 1, activities_created: 1,
                             assignees_unmatched: 1, labels_added: 2)
  end

  it 'leaves "Bloquear IA" off by default and marks only the contacts it creates with AI_BLOCK created' do
    existing = create(:contact, account: account, phone_number: '+5521987650002')

    expect(import).to include(contacts_ai_blocked: 0)
    expect(CrmContactAiBlock.count).to eq(0)

    stats = import(batch: 'teste-2', ai_block: 'created') # nothing new: the contacts already exist now
    expect(stats).to include(contacts_ai_blocked: 0)

    InboxHistoryImport::Rollback.new(account: account, batch: 'teste-1').perform!
    expect(import(batch: 'teste-3', ai_block: 'created', dry_run: true)).to include(contacts_ai_blocked: 1)
    expect(import(batch: 'teste-3', ai_block: 'created')).to include(contacts_ai_blocked: 1, contacts_created: 1)
    expect(CrmContactAiBlock.pluck(:contact_id)).to eq([inbox.conversations.find_by!(identifier: 'inbox_history_import:c1').contact_id])
    expect(CrmContactAiBlock.blocked?(existing)).to be(false)
  end

  it 'refuses an unknown AI_BLOCK' do
    expect { described_class.new(account: account, inbox: inbox, source: source, batch: 'teste-4', ai_block: 'all') }
      .to raise_error(ArgumentError, /ai_block/)
  end

  it 'counts a new customer once in a dry run, as the real run does' do
    conversations[1]['contato']['telefone'] = '+552187650001' # c1's customer, without the ninth digit

    expect(import(dry_run: true)).to include(contacts_created: 1, contacts_reused: 1)
    expect(import).to include(contacts_created: 1, contacts_reused: 1)
  end

  it 'drops the NUL character the database does not take, instead of failing the conversation' do
    messages[0]['texto'] = "Olá,\u0000 vim pelo anúncio"
    messages[0]['referral'] = referral.merge('body' => "Texto\u0000 do anúncio")
    messages[2]['anexos'][0]['nome'] = "foto\u0000.png"
    conversations[0]['contato']['nome'] = "[TESTE]\u0000 Cliente"

    expect(import).to include(conversations_created: 2, conversations_failed: 0)
    first = inbox.conversations.find_by!(identifier: 'inbox_history_import:c1').messages
                 .find { |message| message.additional_attributes.dig('import', 'external_id') == 'm1' }
    expect(first.content).to eq('Olá, vim pelo anúncio')
    expect(first.content_attributes['referral']['body']).to eq('Texto do anúncio')
    expect(Contact.find_by(phone_number: '+5521987650001').name).to eq('[TESTE] Cliente')
  end

  it 'imports again only the conversations asked for' do
    stats = import(only: [' c2', ''])

    expect(stats).to include(conversations_seen: 1, conversations_created: 1, conversations_failed: 0)
    expect(inbox.conversations.pluck(:identifier)).to eq(['inbox_history_import:c2'])
  end

  it 'refuses a list of conversations with no id, instead of importing all or none' do
    [[], [''], [' ', '  ']].each do |only|
      expect { import(only: only) }.to raise_error(ArgumentError, /only sem nenhum id/)
    end
    expect(inbox.conversations.count).to eq(0)
  end

  describe 'with INVALID_PHONE=import' do
    let(:without_phone) { inbox.conversations.find_by!(identifier: 'inbox_history_import:c3') }

    it 'brings the conversation with a contact without phone, in the blacklist, without any note of its own' do
      stats = import(invalid_phone: 'import')

      expect(stats).to include(conversations_created: 3, conversations_skipped_invalid_phone: 0, conversations_invalid_phone_imported: 1,
                               contacts_blacklisted: 1, messages_left_out: 0, conversations_failed: 0)
      contact = without_phone.contact
      expect(contact).to have_attributes(phone_number: nil, name: '[TESTE] Sem telefone')
      expect(contact.additional_attributes['import']).to include('telefone_original' => '123', 'telefone_invalido' => true,
                                                                 'contato_sem_telefone' => 'k3', 'batch' => 'teste-1')
      expect(without_phone.contact_inbox.source_id).to eq('sem-telefone:k3')
      expect([contact, inbox.conversations.find_by!(identifier: 'inbox_history_import:c1').contact].map { |c| ContactBlacklist.blocked?(c) })
        .to eq([true, false])
      expect(without_phone.messages.where(private: true)).to be_empty
      message = without_phone.messages.sole
      expect(message).to have_attributes(content: 'Oi', message_type: 'incoming', sender: contact)
    end

    it 'lets nothing be sent to that contact' do
      import(invalid_phone: 'import')

      reply = without_phone.messages.new(account: account, inbox: inbox, message_type: :outgoing, content: 'Resposta de teste')
      expect(reply).not_to be_valid
      expect(reply.errors[:base].join).to include('blacklist')
      expect(without_phone.messages.new(account: account, inbox: inbox, message_type: :outgoing, private: true, content: 'Nota')).to be_valid
      expect(inbox.bot_answers?(without_phone.contact)).to be(false)
    end

    it 'writes nothing the second time and only counts in a dry run' do
      expect { import(invalid_phone: 'import', dry_run: true) }.not_to(change { counts + [ContactBlacklistEntry.count] })
      expect(import(invalid_phone: 'import', dry_run: true)).to include(conversations_invalid_phone_imported: 1, contacts_blacklisted: 1,
                                                                        contacts_created: 3)
      import(invalid_phone: 'import')

      expect { import(invalid_phone: 'import') }.not_to(change { counts + [ContactBlacklistEntry.count] })
      expect(import(invalid_phone: 'import', dry_run: true)).to include(contacts_blacklisted: 0,
                                                                        contacts_created: 0, conversations_unchanged: 3)
    end

    it 'reuses the contact of another conversation of the same person and never takes a phone it cannot read' do
      conversations << { 'id' => 'c4', 'contato' => { 'id' => 'k3', 'nome' => '[TESTE] Sem telefone', 'telefone' => '123',
                                                      'telefone_valido' => false },
                         'mensagens' => [{ 'id' => 'x2', 'direcao' => 'entrada', 'texto' => 'De novo', 'data' => '2026-12-05T08:00:00-03:00' }] }
      conversations << { 'id' => 'c5', 'contato' => { 'id' => nil, 'nome' => nil, 'telefone' => 'abc', 'telefone_valido' => true },
                         'mensagens' => [{ 'id' => 'x3', 'direcao' => 'entrada', 'texto' => 'Oi', 'data' => '2026-12-06T08:00:00-03:00' }] }

      expect(import(invalid_phone: 'import')).to include(conversations_invalid_phone_imported: 3, contacts_created: 4, contacts_reused: 1,
                                                         contacts_blacklisted: 2, conversations_failed: 0)
      expect(inbox.conversations.find_by!(identifier: 'inbox_history_import:c4').contact_id).to eq(without_phone.contact_id)
      other = inbox.conversations.find_by!(identifier: 'inbox_history_import:c5').contact
      expect(other).to have_attributes(phone_number: nil, name: 'Sem telefone válido (origem conversa-c5)')
      expect(ContactBlacklist.blocked?(other)).to be(true)
    end

    it 'keeps leaving them out by default and refuses an unknown value' do
      expect(import).to include(conversations_skipped_invalid_phone: 1, conversations_invalid_phone_imported: 0)
      expect(ContactBlacklistEntry.count).to eq(0)
      expect { import(invalid_phone: 'all') }.to raise_error(ArgumentError, /invalid_phone/)
    end

    it 'is undone by batch with its blacklist entry' do
      import(invalid_phone: 'import')

      InboxHistoryImport::Rollback.new(account: account, batch: 'teste-1').perform!

      expect(account.conversations.count).to eq(0)
      expect(account.contacts.count).to eq(0)
      expect(ContactBlacklistEntry.count).to eq(0)
      expect(ContactBlacklistIdentity.count).to eq(0)
    end
  end

  describe 'checking the totals' do
    let(:importer) { described_class.new(account: account, inbox: inbox, source: source, batch: 'teste-1') }

    it 'compares what it read with the source totals and what it handled' do
      importer.perform
      check = importer.reconciliation(source.totals)

      expect(check['origem_x_lido']['mensagens']).to eq('origem' => 9, 'lido' => 9)
      expect(check['origem_x_lido'].transform_values { |item| item['lido'] })
        .to eq('mensagens' => 9, 'notas' => 1, 'eventos' => 1, 'anexos' => 2, 'anexos_indisponiveis' => 1)
      expect(check['lido_x_tratado']).to eq('mensagens_lidas' => 9, 'gravadas_puladas_ou_fora' => 9, 'confere' => true)
    end

    it 'shows the messages of a conversation that failed, with counts that match the database' do
      allow(Label).to receive(:find_or_create_by!).and_raise(ActiveRecord::ActiveRecordError)

      stats = importer.perform

      expect(stats).to include(conversations_failed: 1, conversations_created: 1, messages_created: 2, notes_created: 0)
      expect(inbox.messages.count).to eq(2)
      expect(importer.reconciliation(source.totals)['lido_x_tratado']).to include('gravadas_puladas_ou_fora' => 3, 'confere' => false)
    end
  end

  it 'stops at LIMIT conversations' do
    expect(import(limit: 1)).to include(conversations_seen: 1, conversations_created: 1)
  end

  it 'imports a conversation listed again only once' do
    allow(source).to receive(:each_conversation).and_yield(conversations[0].except('mensagens'))
                                                .and_yield(conversations[0].except('mensagens'))

    importer = described_class.new(account: account, inbox: inbox, source: source, batch: 'teste-1')

    expect(importer.perform).to include(conversations_seen: 1, conversations_revisited: 1, conversations_created: 1,
                                        conversations_unchanged: 1, messages_created: 6, messages_skipped: 6)
    expect(inbox.conversations.count).to eq(1)
    expect(importer.reconciliation({})['lido_x_tratado']).to include('mensagens_lidas' => 6, 'confere' => true)
  end

  it 'refuses an export of another number' do
    channel.update_columns(phone_number: '+552100000009') # rubocop:disable Rails/SkipsModelValidations

    expect { import }.to raise_error(ArgumentError, /número/)
  end

  it 'is undone by batch, keeping what it did not create' do
    other = create(:conversation, account: account, inbox: inbox)
    import

    plan = InboxHistoryImport::Rollback.new(account: account, batch: 'teste-1').plan
    expect(plan).to eq(conversations: 2, messages: 8, attachments: 2, contacts: 2)

    InboxHistoryImport::Rollback.new(account: account, batch: 'teste-1').perform!

    expect(account.conversations.pluck(:id)).to eq([other.id])
    expect(account.contacts.pluck(:id)).to eq([other.contact_id])
    expect(Attachment.count).to eq(0)
  end

  # The "old install" is a fictitious inbox of this test database, read through the same connection
  # (the test transaction); its bucket is a stubbed S3 client. No real database or bucket.
  describe 'files from the old Chatwoot install' do # rubocop:disable RSpec/MultipleMemoizedHelpers
    let(:old_inbox) { create(:inbox, account: create(:account)) }
    let(:old_message) { create(:message, account: old_inbox.account, inbox: old_inbox) }
    let(:avatar) { Rails.root.join('spec/assets/avatar.png') }
    let!(:old_attachment) do
      old_message.attachments.new(account_id: old_message.account_id, file_type: :image).tap do |item|
        item.file.attach(io: File.open(avatar, 'rb'), filename: 'antiga.png', content_type: 'image/png')
        item.save!
        item.file.blob.update_columns(service_name: 's3_compatible') # rubocop:disable Rails/SkipsModelValidations -- as in the old install
      end
    end
    let(:s3) { Aws::S3::Client.new(stub_responses: true) }
    let(:legacy) do
      InboxHistoryImport::LegacyChatwoot.new(inbox_ids: [old_inbox.id], s3_client: s3, bucket: 'balde-antigo-teste',
                                             connection: ActiveRecord::Base.connection.raw_connection)
    end
    let(:lost) { inbox.messages.where("additional_attributes -> 'import' ->> 'external_id' = 'm6'").first }

    before do
      messages[5]['origem_chatwoot'] = { 'caixa' => old_inbox.id, 'conversa' => old_message.conversation_id, 'mensagem' => old_message.id }
      s3.stub_responses(:get_object, { body: File.binread(avatar) })
    end

    it 'copies the file the export lacks into the current storage, once' do
      stats = import(legacy: legacy)

      expect(stats).to include(legacy_attachments_imported: 1, attachments_unavailable: 0, attachments_imported: 1, legacy_attachments_not_found: 0)
      copy = lost.attachments.sole
      expect(copy.meta).to eq('import_external_id' => 'a2', 'import_file_id' => "chatwoot-blob:#{old_attachment.file.blob.id}",
                              'import_origin' => 'chatwoot_antigo', 'legacy_attachment_id' => old_attachment.id)
      expect(copy.file.blob).not_to eq(old_attachment.file.blob)
      expect(copy.file.blob.service_name).to eq(ActiveStorage::Blob.service.name.to_s)
      expect(copy.file.blob.checksum).to eq(old_attachment.file.blob.checksum)
      expect(lost.content).to be_nil
      expect(lost.additional_attributes['import']).not_to have_key('unavailable_attachments')
    end

    it 'downloads from the old bucket once, also when it runs twice' do
      import(legacy: legacy)

      expect(import(batch: 'teste-2', legacy: legacy)).to include(legacy_attachments_skipped: 1, legacy_attachments_imported: 0)
      expect(lost.attachments.count).to eq(1)
      expect(s3.api_requests.map { |request| request[:params] })
        .to contain_exactly(include(bucket: 'balde-antigo-teste', key: old_attachment.file.blob.key))
    end

    it 'recovers the file of a message imported before, removing its notice' do
      import
      expect(lost.content).to eq(format(described_class::UNAVAILABLE_ATTACHMENT, name: 'perdida.jpg'))

      expect(import(batch: 'teste-2', legacy: legacy)).to include(legacy_attachments_imported: 1)
      expect(lost.reload.content).to be_nil
      expect(lost.additional_attributes['import']).not_to have_key('unavailable_attachments')
      expect(lost.attachments.sole.meta['import_origin']).to eq('chatwoot_antigo')
    end

    it 'keeps the notice when the old bucket no longer has the file' do
      s3.stub_responses(:get_object, 'NoSuchKey')

      expect(import(legacy: legacy)).to include(legacy_attachments_unavailable: 1, legacy_attachments_imported: 0)
      expect(lost.attachments).to be_empty
      expect(lost.content).to eq(format(described_class::UNAVAILABLE_ATTACHMENT, name: 'perdida.jpg'))
      expect(lost.additional_attributes.dig('import', 'unavailable_attachments')).to eq([{ 'name' => 'perdida.jpg',
                                                                                           'reason' => 'nao_copiado_na_importacao' }])
    end

    it 'refuses a file that does not match the checksum of the old install' do
      s3.stub_responses(:get_object, { body: 'outro conteúdo' })

      expect(import(legacy: legacy)).to include(legacy_attachments_failed: 1)
      expect(lost.attachments).to be_empty
      expect(lost.content).to eq(format(described_class::UNAVAILABLE_ATTACHMENT, name: 'perdida.jpg'))
    end

    it 'reads only the allowed old inboxes' do
      other = InboxHistoryImport::LegacyChatwoot.new(inbox_ids: [old_inbox.id + 1000], s3_client: s3, bucket: 'balde-antigo-teste',
                                                     connection: ActiveRecord::Base.connection.raw_connection)

      expect(import(legacy: other)).to include(legacy_attachments_not_found: 1, attachments_unavailable: 1)
      expect(s3.api_requests).to be_empty
    end

    it 'only counts in a dry run' do
      stats = nil

      expect { stats = import(dry_run: true, legacy: legacy) }.not_to(change { counts })
      expect(stats).to include(legacy_attachments_imported: 1, attachments_unavailable: 0)
      expect(s3.api_requests).to be_empty
    end

    it 'checks the files of the batch in the current storage, by origin' do
      import(legacy: legacy)

      check = InboxHistoryImport::FilesCheck.new(account: account, batch: 'teste-1').perform
      expect(check).to include('anexos' => 3, 'no_armazenamento' => 3, 'arquivos_distintos' => 2, 'avisos_de_anexo_indisponivel' => 0,
                               'por_origem' => { 'exportacao' => 2, 'chatwoot_antigo' => 1 }, 'confere' => true)

      blob = lost.attachments.sole.file.blob
      blob.service.delete(blob.key)
      missing = InboxHistoryImport::FilesCheck.new(account: account, batch: 'teste-1').perform
      expect(missing).to include('objeto_ausente' => [lost.attachments.sole.id], 'confere' => false)
      expect(InboxHistoryImport::FilesCheck.new(account: account, batch: 'teste-1', require_remote: true).perform['confere']).to be(false)
    end

    it 'needs the bucket in production, also when the disk service class is not loaded' do
      expect(InboxHistoryImport::FilesCheck.new(account: account, batch: 'nenhum', require_remote: true).perform['confere']).to be(false)

      hide_const('ActiveStorage::Service::DiskService')
      bucket = instance_double(ActiveStorage::Service, name: :amazon)
      allow(ActiveStorage::Blob).to receive(:service).and_return(bucket)
      expect(InboxHistoryImport::FilesCheck.new(account: account, batch: 'nenhum', require_remote: true).perform)
        .to include('servico' => 'amazon', 'anexos' => 0, 'confere' => true)
    end

    it 'opens its own connection read only and needs every setting' do
      config = ActiveRecord::Base.connection_db_config.configuration_hash
      own = InboxHistoryImport::LegacyChatwoot.new(database: config[:database], inbox_ids: [old_inbox.id], s3_client: s3, bucket: 'b')

      expect(own.files_for('caixa' => old_inbox.id, 'mensagem' => -1)).to eq([])
      expect(own.files_for('caixa' => old_inbox.id, 'mensagem' => 999_999_999)).to eq([])
      expect(own.send(:connection).exec('SHOW transaction_read_only').getvalue(0, 0)).to eq('on')
      own.close
      expect(InboxHistoryImport::LegacyChatwoot.from_env({})).to be_nil
      expect do
        InboxHistoryImport::LegacyChatwoot.from_env('LEGACY_CHATWOOT_DATABASE' => 'antigo')
      end.to raise_error(ArgumentError, /LEGACY_STORAGE_BUCKET/)
    end
  end
end

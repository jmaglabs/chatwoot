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
                               contacts_created: 2, messages_created: 8, notes_created: 1, assignee_notes_created: 1,
                               activities_created: 1, messages_left_out: 1,
                               attachments_imported: 1, attachments_reused: 1, attachments_unavailable: 1, attachments_failed: 0,
                               conversations_failed: 0, open_in_source: 1)
      expect(inbox.conversations.find_by(identifier: 'inbox_history_import:c3')).to be_nil
    end

    it 'keeps the order and dates, with a note for the agent missing here' do
      expect(imported.map(&:content)).to eq([
                                              format(described_class::UNMATCHED_ASSIGNEE_NOTE, name: 'Fulano Sem Conta'),
                                              'Olá, vim pelo anúncio', 'Conversa atribuída a Fulano Sem Conta', 'Bom dia! Segue a foto',
                                              'Nota interna de teste', 'Olá Cliente, podemos continuar?',
                                              format(described_class::UNAVAILABLE_ATTACHMENT, name: 'perdida.jpg')
                                            ])
      expect(imported.first.private).to be(true)
      expect(imported.second.created_at).to eq(Time.zone.parse('2026-12-01T13:00:00Z'))
      expect(conversation.created_at).to eq(Time.zone.parse('2026-12-01T13:00:00Z'))
      expect(conversation.last_activity_at).to eq(Time.zone.parse('2026-12-02T12:30:00Z'))
    end

    it 'keeps the customer message with the ad and the WhatsApp id' do
      first = imported.second
      expect(first).to be_incoming
      expect(first.sender).to eq(conversation.contact)
      expect(first.content_attributes['referral']).to eq(referral)
      expect(first.source_id).to eq('wamid.TESTE1')
    end

    it 'writes events as activity and the agent reply with status, quote and file' do
      event = imported[2]
      photo = imported[3]
      expect(event).to be_activity
      expect(event.sender).to be_nil
      expect(photo.sender).to eq(agent)
      expect(photo.status).to eq('read')
      expect(photo.content_attributes['in_reply_to']).to eq(imported.second.id)
      expect(photo.attachments.first.file).to be_attached
      expect(photo.attachments.first.meta).to eq('import_external_id' => 'a1', 'import_file_id' => 'f1')
    end

    it 'keeps notes, templates and the name of agents missing here' do
      note = imported[4]
      template = imported[5]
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
      expect(second.messages.reorder(:id).last.attachments.first.file.blob).to eq(imported[3].attachments.first.file.blob)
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
                             contacts_created: 2, conversations_skipped_invalid_phone: 1, notes_created: 1, activities_created: 1)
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
    expect(plan).to eq(conversations: 2, messages: 9, attachments: 2, contacts: 2)

    InboxHistoryImport::Rollback.new(account: account, batch: 'teste-1').perform!

    expect(account.conversations.pluck(:id)).to eq([other.id])
    expect(account.contacts.pluck(:id)).to eq([other.contact_id])
    expect(Attachment.count).to eq(0)
  end
end

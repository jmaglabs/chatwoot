require 'rails_helper'
require 'pdf-reader'

RSpec.describe ConversationExports::GenerateJob do
  let(:account) { create(:account, name: 'Conta Ficticia') }
  let(:inbox) { create(:inbox, account: account, name: 'Caixa Teste') }
  let(:agent) { create(:user, account: account, name: 'Agente Teste', display_name: 'Gi', email: 'agente.teste@example.com') }
  let(:contact) { create(:contact, account: account, name: 'Cliente Ficticio', phone_number: '+5511900000000', email: 'cliente@example.com') }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact, assignee: agent) }
  let(:export) do
    create_export(include_private: false)
  end

  def create_export(include_private:, since: nil)
    conversation.exports.create!(account: account, user: agent,
                                 options: { 'include_private' => include_private, 'since' => since,
                                            'time_zone' => 'America/Sao_Paulo', 'locale' => 'pt_BR' })
  end

  def message(attrs)
    create(:message, { account: account, inbox: inbox, conversation: conversation }.merge(attrs))
  end

  def pdf_text(record)
    PDF::Reader.new(StringIO.new(record.file.download)).pages.map(&:text).join("\n").gsub(/\s+/, ' ')
  end

  before do
    travel_to(Time.zone.parse('2026-12-16 20:01:02 UTC')) do
      message(message_type: :incoming, sender: contact, content: 'Olá, preciso de ajuda 🙏',
              content_attributes: { referral: { 'headline' => 'Anuncio Ficticio', 'source_id' => 'AD-123', 'source_type' => 'ad' } })
    end
    travel_to(Time.zone.parse('2026-12-16 20:03:00 UTC')) do
      message(message_type: :activity, sender: nil, content: 'Conversa atribuída a Agente Teste')
      reply = message(message_type: :outgoing, sender: agent, content: 'Claro, posso ajudar.', status: :read)
      attachment = reply.attachments.new(account_id: account.id, file_type: :image)
      attachment.file.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')
      attachment.save!
      message(message_type: :outgoing, sender: agent, content: 'Nota interna secreta', private: true)
      message(message_type: :outgoing, sender: agent, content: 'Mensagem que falhou', status: :failed,
              content_attributes: { external_error: 'Número inválido' })
      message(message_type: :incoming, sender: contact, content: 'This message was deleted', content_attributes: { deleted: true })
      message(message_type: :incoming, sender: contact, content: "Texto novo \uE000",
              content_attributes: { is_edited: true, previous_content: 'Texto antigo' })
    end
  end

  context 'with a generated PDF' do
    let(:text) { pdf_text(export.reload) }

    before do
      described_class.perform_now(export.id)
      File.binwrite(ENV['EXPORT_PDF_OUT'], export.reload.file.download) if ENV['EXPORT_PDF_OUT']
    end

    it 'records the result, both hashes and the 30-day expiry' do
      export.reload
      expect(export).to be_completed
      expect(export.messages_count).to eq(6)
      expect(export.expires_at).to be_within(1.minute).of(ConversationExport::RETENTION.from_now)
      expect(export.content_sha256).to match(/\A\h{64}\z/)
      expect(export.file_sha256).to eq(Digest::SHA256.hexdigest(export.file.download))
      expect(export.file_size).to eq(export.file.byte_size)
    end

    it 'prints the header' do
      expect(text).to include('Auditoria de conversa', 'Conta Ficticia', 'Caixa Teste', "##{conversation.display_id}")
      expect(text).to include('Cliente Ficticio', '+5511900000000', 'cliente@example.com', 'agente.teste@example.com')
      expect(text).to include('America/Sao_Paulo', 'Notas privadas', 'Não incluídas')
    end

    it 'prints each message with time zone, author, direction and delivery' do
      expect(text).to include('16/12/2026 17:01:02 (UTC-03:00)')
      expect(text).to match(/Cliente Ficticio\s+Cliente/).and match(/Gi \(Agente Teste\)\s+Agente/)
      expect(text).to include('Recebida (cliente → empresa)', 'Enviada (empresa → cliente)', 'Lida', 'Falhou: Número inválido')
      expect(text).not_to include('Nota interna secreta')
    end

    it 'prints events, the ad card, deleted and edited markers and emoji' do
      expect(text).to include('Conversa atribuída a Agente Teste', 'Título: Anuncio Ficticio', 'AD-123')
      expect(text).to match(/Agente Teste.*Sistema · Evento da conversa · Tipo: texto/m)
      expect(text).to include('🙏', 'Mensagem apagada', 'Mensagem editada', 'Texto antigo')
      expect(text).not_to include('[U+1F64F]')
    end

    it 'prints private-use characters as their code instead of a font icon' do
      expect(text).to include('Texto novo [U+E000]')
    end

    it 'numbers the messages and closes with the stamp' do
      expect(text).to include('#1 ', '#6 ', 'Fim do registro', "Exportação ##{export.id} · 6 mensagens")
    end

    it 'lists attachments with their SHA-256 and prints the footer hash on every page' do
      expect(text).to include('avatar.png', Digest::SHA256.file(Rails.root.join('spec/assets/avatar.png')).hexdigest)
      pages = PDF::Reader.new(StringIO.new(export.reload.file.download)).pages
      pages.each_with_index do |page, index|
        expect(page.text.gsub(/\s+/, ' ')).to include("Página #{index + 1} de #{pages.size}", export.content_sha256)
      end
    end
  end

  it 'includes private notes when asked' do
    with_notes = create_export(include_private: true)
    described_class.perform_now(with_notes.id)

    text = pdf_text(with_notes.reload)
    expect(text).to include('Nota interna secreta', 'NOTA PRIVADA')
    expect(with_notes.messages_count).to eq(7)
  end

  it 'respects the period filter' do
    later = create_export(include_private: false, since: '2026-12-16T20:02:00Z')
    described_class.perform_now(later.id)

    text = pdf_text(later.reload)
    expect(later.messages_count).to eq(5)
    expect(text).not_to include('preciso de ajuda')
  end

  it 'hashes the header of an export with no messages' do
    empty = create_export(include_private: false, since: '2026-12-17T00:00:00Z')
    described_class.perform_now(empty.id)

    empty.reload
    expect(empty).to be_completed
    expect(empty.messages_count).to eq(0)
    expect(empty.content_sha256).to match(/\A\h{64}\z/)
    text = pdf_text(empty)
    expect(text).to include('Nenhuma mensagem', empty.content_sha256)
  end

  it 'prints the title, footer and buttons of a WhatsApp template' do
    channel = create(:channel_whatsapp, account: account, sync_templates: false, validate_provider_config: false, message_templates: [
                       { 'name' => 'aviso_exemplo', 'language' => 'pt_BR', 'status' => 'APPROVED', 'components' => [
                         { 'type' => 'HEADER', 'format' => 'DOCUMENT' }, { 'type' => 'BODY', 'text' => 'Segue o arquivo.' },
                         { 'type' => 'FOOTER', 'text' => 'Rodape Exemplo' },
                         { 'type' => 'BUTTONS', 'buttons' => [{ 'type' => 'URL', 'text' => 'Ver pedido', 'url' => 'https://loja.example.com/p' }] }
                       ] }
                     ])
    other = create(:conversation, account: account, inbox: channel.inbox, contact: contact)
    header = { 'media_url' => 'https://arquivos.example.com/a.pdf', 'media_type' => 'document', 'media_name' => 'exemplo.pdf' }
    create(:message, account: account, inbox: channel.inbox, conversation: other, message_type: :outgoing, sender: agent, content: 'Segue o arquivo.',
                     additional_attributes: { 'template_params' => { 'name' => 'aviso_exemplo', 'language' => 'pt_BR',
                                                                     'processed_params' => { 'header' => header } } })
    record = other.exports.create!(account: account, user: agent,
                                   options: { 'include_private' => false, 'time_zone' => 'America/Sao_Paulo', 'locale' => 'pt_BR' })
    described_class.perform_now(record.id)

    text = pdf_text(record.reload)
    expect(text).to include('Modelo: aviso_exemplo · pt_BR', 'Documento: exemplo.pdf', 'Segue o arquivo.', 'Rodape Exemplo')
    expect(text).to include('Botão: Ver pedido · https://loja.example.com/p')
    expect(text).not_to include('arquivos.example.com')
  end

  it 'does not print permanent storage links of the attachments' do
    described_class.perform_now(export.id)

    expect(pdf_text(export.reload)).not_to include('/rails/active_storage/')
  end

  it 'gives the same content hash for the same data' do
    described_class.perform_now(export.id)
    first = export.reload.content_sha256
    again = ConversationExports::Content.new(export).prepare
    again.each_entry { |_entry| nil }

    expect(again.content_sha256).to eq(first)
  end

  it 'keeps chronological order across batches' do
    stub_const('ConversationExports::Content::BATCH_SIZE', 2)
    imported = message(message_type: :incoming, sender: contact, content: 'Importada depois', created_at: Time.zone.parse('2026-12-16 19:00:00 UTC'))
    content = ConversationExports::Content.new(export).prepare
    times = []
    content.each_entry { |entry| times << [entry.message.created_at, entry.message.id] }

    expect(times).to eq(times.sort)
    expect(times.size).to eq(content.total)
    expect(times.first.last).to eq(imported.id)
  end

  it 'marks the export as failed when the conversation is too large' do
    stub_const('ConversationExport::MAX_MESSAGES', 2)
    described_class.perform_now(export.id)

    expect(export.reload).to be_failed
    expect(export.error_message).to eq('too_many_messages')
    expect(export.file).not_to be_attached
  end

  it 'tells the requester over ActionCable' do
    expect { described_class.perform_now(export.id) }
      .to have_enqueued_job(ActionCableBroadcastJob)
      .with([agent.pubsub_token], 'conversation_export.updated', hash_including(id: export.id, status: 'completed'))
  end

  it 'skips exports that are not pending' do
    export.update!(status: :completed)

    expect { described_class.perform_now(export.id) }.not_to(change { export.reload.updated_at })
  end
end

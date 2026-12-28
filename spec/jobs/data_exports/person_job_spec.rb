require 'rails_helper'
require 'zip'
require 'pdf-reader'

RSpec.describe DataExports::PersonJob do
  let(:account) { create(:account, locale: 'pt_BR') }
  let(:admin) { create(:user, account: account, role: :administrator, name: 'Bia Teste', display_name: 'Bia Teste', email: 'bia.teste@example.com') }
  let(:contact) do
    create(:contact, account: account, name: 'Ana Fictícia', email: 'ana.ficticia@example.com', phone_number: '+5511900000001',
                     custom_attributes: { 'cpf' => '000.000.000-00' }, additional_attributes: { 'city' => 'Recife', 'api_token' => 'nao-sai' })
  end
  let(:conversation) { create(:conversation, account: account, contact: contact) }
  let(:options) { {} }
  let(:export) do
    DataExports::CreationService.new(account: account, initiated_by: admin, type: 'person',
                                     options: { 'contact_id' => contact.id, 'time_zone' => 'America/Sao_Paulo' }.merge(options)).perform
  end
  let(:entries) do
    described_class.perform_now(export, export.active_run_id)
    files = {}
    Zip::InputStream.open(StringIO.new(export.reload.export_file.download)) do |zip|
      while (entry = zip.get_next_entry)
        files[entry.name] = zip.read
      end
    end
    files
  end
  let(:data) { JSON.parse(entries.fetch('dados.json')) }
  let(:summary) { PDF::Reader.new(StringIO.new(entries.fetch('resumo.pdf'))).pages.map(&:text).join("\n").gsub(/\s+/, ' ') }

  def message(content, **attributes)
    create(:message, account: account, inbox: conversation.inbox, conversation: conversation, content: content, sender: contact, **attributes)
  end

  def attach(record, name: 'comprovante fictício.png')
    record.attachments.new(account: account, file_type: :image)
          .tap { |item| item.file.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: name, content_type: 'image/png') }.save!
    record.attachments.last
  end

  it 'publishes a ZIP with the data file, the summary, the notice and the files of the person', :aggregate_failures do
    message('Bom dia, quero meus dados')
    reply = message('Claro, já separo', message_type: :outgoing, sender: admin)
    attachment = attach(reply)
    path = "anexos/conversa-#{conversation.reload.display_id}/#{attachment.id}-comprovante ficticio.png"

    expect(entries.keys).to contain_exactly(path, 'dados.json', 'resumo.pdf', 'LEIA-ANTES-DE-ENTREGAR.txt')
    expect(entries[path].b).to eq(Rails.root.join('spec/assets/avatar.png').binread)
    expect(export).to have_attributes(status: 'completed', processed_records: 1, total_records: 1)
    expect(export.export_file.filename.to_s).to eq("dados-da-pessoa-#{contact.id}-#{export.id}.zip")
    expect(export.name).to start_with("Dados da pessoa · contato #{contact.id}")

    messages = data['conversations'].sole['messages']
    expect(messages.map { |row| row.values_at('author', 'author_name', 'content') })
      .to eq([['person', 'Ana Fictícia', 'Bom dia, quero meus dados'], ['agent', 'Bia Teste', 'Claro, já separo']])
    expect(messages.last['attachments'].sole).to include('file' => path, 'name' => 'comprovante fictício.png')
    expect(data['person']).to include('email' => 'ana.ficticia@example.com', 'custom_attributes' => { 'cpf' => '000.000.000-00' })
    expect(data['person']['additional_attributes']).to include('city' => 'Recife')
    expect(data['person']['additional_attributes']).not_to have_key('api_token')
    expect(data['not_included']).to be_empty
    expect(summary).to include('Dados da pessoa', 'Ana Fictícia', 'ana.ficticia@example.com', 'quero meus dados', 'comprovante fictício.png')
    expect(summary.downcase).not_to include('translation missing')
  end

  it 'includes the reactions on each message, of the person and of the company' do
    liked = message('Obrigada')
    create(:message_reaction, message: liked, side: :customer, emoji: '🙏')
    create(:message_reaction, message: liked, side: :business, emoji: '👍', user: admin)
    removed = message('Até logo')
    create(:message_reaction, message: removed, side: :customer, emoji: nil)

    rows = data['conversations'].sole['messages']
    expect(rows.first['reactions'].map { |row| row.values_at('author', 'emoji') }).to contain_exactly(%w[person 🙏], %w[company 👍])
    expect(rows.last).not_to have_key('reactions')
  end

  it 'includes what the person commented on Instagram, and only that', :aggregate_failures do
    inbox = create(:channel_instagram, account: account).inbox
    contact.update!(additional_attributes: { 'social_instagram_user_name' => 'ana.ficticia' })
    post = create(:instagram_post, inbox: inbox, permalink: 'https://www.instagram.com/p/ficticio/')
    create(:instagram_comment, instagram_post: post, username: 'ana.ficticia', text: 'Quero saber o preço')
    create(:instagram_comment, instagram_post: post, username: 'caio.ficticio', text: 'Comentário de outra pessoa')

    expect(data['instagram_comments'].sole).to include('username' => 'ana.ficticia', 'content' => 'Quero saber o preço', 'post_url' => post.permalink)
    expect(summary).to include('Comentários em publicações', 'Quero saber o preço')
    expect(summary).not_to include('outra pessoa')
  end

  it 'works with social profiles in any shape' do
    contact.update!(additional_attributes: { 'social_profiles' => '@ana.ficticia' })

    expect(data['person']['name']).to eq(contact.name)
  end

  it 'never includes data of another person or another account', :aggregate_failures do
    message('Minha mensagem')
    other = create(:contact, account: account, name: 'Caio Fictício', email: 'caio@example.com')
    create(:message, account: account, conversation: create(:conversation, account: account, contact: other), sender: other,
                     content: 'Segredo do Caio')
    create(:note, account: account, contact: other, content: 'Nota do Caio')
    create(:message, content: 'Outra conta')

    everything = entries.values.join.b + summary.b
    expect(everything).not_to include('Segredo do Caio'.b)
    expect(everything).not_to include('Nota do Caio'.b)
    expect(everything).not_to include('caio@example.com'.b)
    expect(everything).not_to include('Outra conta'.b)
  end

  it 'takes only what the person wrote from conversations of other contacts', :aggregate_failures do
    other = create(:contact, account: account, name: 'Caio Fictício')
    foreign = create(:conversation, account: account, contact: other)
    create(:message, account: account, conversation: foreign, sender: contact, content: 'Respondi em cópia')
    create(:message, account: account, conversation: foreign, sender: other, content: 'Texto do Caio')
    message('Também estou aqui', sender: other)

    expect(data['messages_in_other_conversations'].pluck('content')).to eq(['Respondi em cópia'])
    third = data['conversations'].sole['messages'].sole
    expect(third['author']).to eq('other_person')
    expect(third).not_to have_key('author_name')
    expect(entries['dados.json']).not_to include('Caio')
    expect(summary).to include('Mensagens da pessoa em conversas de outros contatos', 'Respondi em cópia')
  end

  context 'with emails answered by somebody in copy' do
    let(:channel) { create(:channel_email, account: account, email: 'suporte@example.com', forward_to_email: 'entrada@example.com') }
    let(:conversation) { channel.inbox.conversations.order(:id).first }
    let(:caio) { account.contacts.from_email('caio.ficticio@example.com') }

    let!(:first) { receive('Ana <ana.ficticia@example.com>', 'Texto da Ana', cc: 'Caio Fictício <Caio.Ficticio@example.com>') }
    let!(:reply) do
      receive('Caio Fictício <Caio.Ficticio@example.com>', 'Texto do Caio',
              cc: 'ana.ficticia@example.com, dora@example.com', in_reply_to: "<#{first.source_id}>")
    end

    def receive(from, text, **headers)
      contact
      mail = Mail.new({ from: from, to: 'suporte@example.com', subject: 'Pedido fictício', body: text, content_type: 'text/plain; charset=UTF-8',
                        message_id: "<#{SecureRandom.hex(8)}@example.com>", date: Time.current }.merge(headers))
      Imap::ImapMailbox.new.process(mail, channel)
      channel.inbox.messages.incoming.order(:id).last
    end

    it 'does not give the person the words nor the addresses of who was copied', :aggregate_failures do
      expect(reply).to have_attributes(conversation_id: first.conversation_id, sender: contact)
      rows = data['conversations'].sole['messages'].select { |row| row['email'] }
      expect(rows.map { |row| row.values_at('author', 'author_name', 'content') })
        .to eq([['person', 'Ana Fictícia', 'Texto da Ana'], ['other_person', nil, 'Texto do Caio']])
      hidden = 'Endereço de outra pessoa (oculto)'
      expect(rows.first['email']).to include('from' => ['ana.ficticia@example.com'], 'to' => ['suporte@example.com'], 'cc' => [hidden])
      expect(rows.last['email']).to include('from' => [hidden], 'cc' => ['ana.ficticia@example.com', hidden])

      everything = entries['dados.json'].force_encoding('UTF-8') + summary
      expect(everything).not_to match(/caio\.ficticio|dora@|Caio Fictício/i)
      expect(summary).to include('Outra pessoa da conversa', 'Endereço de outra pessoa (oculto)')
      expect(entries['LEIA-ANTES-DE-ENTREGAR.txt'].force_encoding('UTF-8')).to include('Outra pessoa da conversa')
    end

    context 'when the person is the one who was copied' do
      let(:options) { { 'contact_id' => caio.id } }

      it 'includes what they wrote in the conversation of the other contact', :aggregate_failures do
        row = data['messages_in_other_conversations'].sole
        expect(row).to include('author' => 'person', 'author_name' => 'Caio Fictício', 'content' => 'Texto do Caio')
        expect(row['email']).to include('from' => ['caio.ficticio@example.com'])
        expect(entries['dados.json'].force_encoding('UTF-8') + summary).not_to match(/ana\.ficticia|Ana Fictícia|Texto da Ana/i)
      end
    end

    it 'keeps as theirs what the person sent from an old address or through a group', :aggregate_failures do
      receive('grupo@example.com', 'Pelo grupo', 'X-Original-Sender': 'ana.ficticia@example.com', in_reply_to: "<#{first.source_id}>")
      contact.update!(email: 'ana.nova@example.com')
      rows = data['conversations'].sole['messages'].select { |row| row['email'] }
      expect(rows.pluck('author')).to eq(%w[person other_person person])
      expect(rows.first['email']['from']).to eq(['ana.ficticia@example.com'])
    end
  end

  it 'includes the transcription of an audio', :aggregate_failures do
    attach(message('Áudio')).update!(meta: { 'transcribed_text' => 'Fala transcrita' })
    expect(data['conversations'].sole['messages'].sole['attachments'].sole['transcription']).to eq('Fala transcrita')
    expect(summary).to include('Transcrição: Fala transcrita')
  end

  context 'with a record of each kind' do
    include_context 'with Twilio voice encryption'

    before do
      message('Nota da equipe', message_type: :outgoing, private: true, sender: admin)
      CrmContactOwner.create!(account: account, contact: contact, user: admin)
      create(:crm_lead_mark, account: account, contact: contact).change_temperature!('hot')
      create(:crm_lead_source_event, lead_source: create(:crm_lead_source, account: account), contact: contact,
                                     payload_excerpt: { 'name' => 'Ana', 'secret' => 'nao-sai' })
      ad = CrmAd.create!(account: account, source_id: 'anuncio-1', headline: 'Anúncio fictício', first_seen_at: 1.day.ago,
                         last_seen_at: 1.day.ago)
      CrmAdClick.create!(account: account, ad: ad, contact: contact, conversation: conversation, inbox: conversation.inbox,
                         message: message('Vim do anúncio'), clicked_at: 1.day.ago)
      create(:crm_conversion_event, account: account, contact: contact, conversation: conversation)
      create(:crm_contact_opt_out, contact: contact)
      funnel = create(:crm_funnel, :with_stages, account: account)
      create(:crm_task, funnel: funnel, stage: funnel.stages.first, conversation: conversation, contact: nil, title: 'Cartão fictício',
                        description: 'Descrição interna', value_cents: 12_345)
      create(:twilio_voice_call, account: account, inbox: create(:channel_twilio_voice, account: account).inbox, contact: contact,
                                 conversation: conversation, recording_sid: "RE#{'0' * 32}")
      WhatsappVoiceCall.create!(account: account, inbox: conversation.inbox, contact: contact, provider_call_id: 'wacid.ficticio')
      create(:conversation_video_call, conversation: conversation, created_by: admin)
      create(:csat_survey_response, account: account, conversation: conversation, contact: contact, message: conversation.messages.first,
                                    rating: 5, feedback_message: 'Muito bom', csat_review_notes: 'Revisão interna')
      create(:crm_campaign_recipient, campaign: create(:crm_campaign, account: account), contact: contact, conversation: conversation)
      create(:crm_followup_run, flow: create(:crm_followup_flow, account: account), contact: contact, conversation: conversation)
      create(:crm_outbound_message, conversation: conversation, content: 'Ainda na fila')
      create(:crm_contact_memory, account: account, contact: contact)
      CrmAiHandoff.create!(account: account, conversation: conversation, reason: 'customer_asked', summary: 'Pediu uma pessoa')
      create(:note, account: account, contact: contact, user: admin, content: 'Anotação do contato')
      create(:conversation_reminder, conversation: conversation, target_user: admin, note: 'Ligar depois')
      SupportCase.create!(conversation: conversation, title: 'Caso fictício', details: 'Detalhe do caso')
      create(:crm_knowledge_suggestion, :contact_memory, account: account, contact: contact)
      create(:instagram_comment, instagram_post: create(:instagram_post, inbox: create(:channel_instagram, account: account).inbox,
                                                                         permalink: 'https://www.instagram.com/p/ficticio/'),
                                 conversation: conversation)
    end

    it 'fills every section and translates every field in the summary', :aggregate_failures do
      DataExports::Person::Records::SECTIONS.each { |name| expect(data[name.to_s]).to be_present, "seção vazia: #{name}" }
      expect(data['person']['responsible']).to eq('Bia Teste')
      expect(data['lead_forms'].sole['submitted_values']).to eq('name' => 'Ana')
      expect(data['tasks'].sole).to include('value' => '123.45', 'description' => 'Descrição interna')
      expect(data['calls'].pluck('provider')).to contain_exactly('twilio', 'whatsapp')
      expect(data['not_included'].sole).to include('kind' => 'call_recording', 'reason' => 'at_provider')
      expect(summary).to include('Anotação interna', 'Nota da equipe', 'Cartões do funil', 'Guardada no serviço de ligações')
      expect(summary.downcase).not_to include('translation missing')
    end

    context 'without the internal notes' do
      let(:options) { { 'include_internal' => false } }

      it 'leaves them out everywhere and says so', :aggregate_failures do
        text = entries['dados.json'].force_encoding('UTF-8') + summary
        ['Nota da equipe', 'Anotação do contato', 'Ligar depois', 'Detalhe do caso', 'Pediu uma pessoa', 'Descrição interna',
         'Revisão interna', 'Prefere falar depois'].each { |content| expect(text).not_to include(content) }
        expect(data).not_to include(*DataExports::Person::Records::INTERNAL_SECTIONS.map(&:to_s))
        expect(data['not_included']).to include('kind' => 'internal_notes', 'reason' => 'not_requested')
        expect(entries['LEIA-ANTES-DE-ENTREGAR.txt'].force_encoding('UTF-8')).to include('ficaram de fora')
      end
    end
  end

  it 'lists a file it cannot read instead of failing or hiding it', :aggregate_failures do
    attachment = attach(message('Segue o arquivo'))
    attachment.file.blob.service.delete(attachment.file.blob.key)

    expect(entries.keys).to contain_exactly('dados.json', 'resumo.pdf', 'LEIA-ANTES-DE-ENTREGAR.txt')
    expect(data['not_included'].sole).to include('kind' => 'attachment', 'id' => attachment.id, 'reason' => 'unavailable')
    expect(summary).to include('O arquivo não está mais no armazenamento')
  end

  it 'stops adding files over the limit and lists the ones left out', :aggregate_failures do
    stub_const('DataExports::Person::Archive::MAX_FILES_BYTES', 10)
    attach(message('Arquivo grande'))
    expect(entries.keys.grep(/anexos/)).to be_empty
    expect(data['not_included'].sole).to include('reason' => 'over_limit')
  end

  it 'keeps every message in the data file when the summary is cut', :aggregate_failures do
    stub_const('DataExports::Person::Archive::MAX_TRANSCRIPT', 2)
    stub_const('DataExports::Person::Archive::BATCH_SIZE', 2)
    Array.new(5) { |index| message("Mensagem #{index}") }
    expect(data['conversations'].sole['messages'].pluck('content')).to eq(Array.new(5) { |index| "Mensagem #{index}" })
    expect(summary).to include('Mensagem 0', 'Este resumo para depois de 2 itens')
    expect(summary).not_to include('Mensagem 4')
  end

  it 'hides the ID that works as the chat credential of the website', :aggregate_failures do
    widget = conversation.contact_inbox
    expect(data['channels'].sole).to include('channel' => 'web_widget', 'source_id' => nil)
    expect(entries['dados.json']).not_to include(widget.source_id)
  end

  it 'exports a person without any conversation', :aggregate_failures do
    contact
    expect(data['conversations']).to be_empty
    expect(summary).to include('Nada guardado.')
  end

  it 'fails without a file when the person who asked is no longer an administrator', :aggregate_failures do
    export
    account.account_users.find_by!(user: admin).update!(role: :agent)
    described_class.perform_now(export, export.active_run_id)
    expect(export.reload).to have_attributes(status: 'failed', error_message: 'Quem pediu esta exportação não é mais administrador da conta.')
    expect(export.export_file).not_to be_attached
  end

  it 'fails with a clear reason when the contact was deleted', :aggregate_failures do
    export
    contact.destroy!
    described_class.perform_now(export, export.active_run_id)
    expect(export.reload).to be_failed
    expect(export.error_message).to include('O contato não existe mais')
  end

  it 'does nothing for an old run', :aggregate_failures do
    described_class.perform_now(export, SecureRandom.uuid)
    expect(export.reload).to be_pending
    expect(export.export_file).not_to be_attached
  end

  it 'publishes nothing when another run takes over', :aggregate_failures do
    message('Oi')
    allow(DataExports::Person::Summary).to receive(:new).and_wrap_original do |method, *args|
      DataExport.find(export.id).update!(active_run_id: SecureRandom.uuid)
      method.call(*args)
    end
    described_class.perform_now(export, export.active_run_id)
    expect(export.reload).to be_processing
    expect(export.export_file).not_to be_attached
  end

  context 'with recordings of Twilio calls' do
    include_context 'with Twilio voice encryption'

    it 'takes our copy, and says which part is only at Twilio', :aggregate_failures do
      inbox = create(:channel_twilio_voice, account: account).inbox
      copied, partial = [%w[a b], %w[c d]].map do |letters|
        sids = letters.map { |letter| "RE#{letter * 32}" }
        create(:twilio_voice_call, inbox: inbox, contact: contact, conversation: conversation, status: 'completed', recording_sid: sids.first,
                                   details: { 'recording_sids' => sids })
      end
      [[copied, 'a'], [copied, 'b'], [partial, 'd']].each do |call, letter|
        call.recordings.attach(io: StringIO.new("ID3 #{letter}"), filename: "RE#{letter * 32}.mp3", content_type: 'audio/mpeg', identify: false)
      end
      paths = [1, 2].map { |part| "anexos/ligacoes/#{copied.display_id}-gravacao-#{part}.mp3" }
      rows = data['calls'].index_by { |row| row['call_number'] }

      expect(paths.map { |path| entries[path] }).to eq(['ID3 a', 'ID3 b'])
      expect(rows[copied.display_id]['recording']).to eq(paths)
      expect(rows[partial.display_id]['recording']).to eq("anexos/ligacoes/#{partial.display_id}-gravacao-2.mp3")
      expect(data['not_included'].select { |row| row['kind'] == 'call_recording' }.pluck('call_number', 'reason'))
        .to eq([[partial.display_id, 'at_provider']])
      expect(summary.downcase).not_to include('translation missing')
    end
  end

  it 'takes the audio and the transcript of WhatsApp calls, and says what is missing', :aggregate_failures do
    calls = %w[ready failed].map do |status|
      WhatsappVoiceCall.create!(account: account, inbox: conversation.inbox, contact: contact, conversation: conversation, agent: admin,
                                status: 'completed', provider_call_id: "wacid.#{status}",
                                details: %w[recording transcript].index_with { { 'media_id' => '1', 'status' => status } })
    end
    document = { transcript: { segments: [{ speaker: 'Business', start: 3, text: 'Bom dia' }, { speaker: 'Customer', start: 61, text: 'Oi' }] } }
    calls.first.recording.attach(io: StringIO.new('OggS'), filename: 'call.ogg', content_type: 'audio/ogg', identify: false)
    calls.first.transcript.attach(io: StringIO.new(document.to_json), filename: 'call.json', content_type: 'application/json', identify: false)
    audio, text = %w[gravacao.ogg transcricao.txt].map { |name| "anexos/ligacoes/#{calls.first.display_id}-#{name}" }

    expect(entries[audio]).to eq('OggS')
    expect(entries[text].force_encoding('UTF-8')).to eq("0:03 Bia Teste: Bom dia\n1:01 Ana Fictícia: Oi")
    expect(data['calls'].find { |row| row['call_number'] == calls.first.display_id }).to include('recording' => audio, 'transcript' => text)
    expect(data['calls'].find { |row| row['call_number'] == calls.last.display_id }.keys).not_to include('recording', 'transcript')
    expect(data['not_included'].select { |row| row['reason'] == 'not_downloaded' }.pluck('kind', 'call_number'))
      .to eq([['call_recording', calls.last.display_id], ['call_transcript', calls.last.display_id]])
    expect(summary).to include('Transcrição de ligação', 'Número da ligação')
    expect(summary.downcase).not_to include('translation missing')
  end
end

require 'rails_helper'

# Dados fictícios.
RSpec.describe Lgpd::ContactAnonymizer do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account, locale: 'pt_BR') }
  let(:admin) { create(:user, account: account, role: :administrator, name: 'Bia Teste') }
  let(:contact) do
    create(:contact, :with_avatar, account: account, name: 'Ana Fictícia', email: 'ana.ficticia@example.com', phone_number: '+5511900000001',
                                   identifier: 'cliente-ficticio-1', location: 'Recife', country_code: 'BR',
                                   custom_attributes: { 'cpf' => '000.000.000-00' }, additional_attributes: { 'city' => 'Recife' })
  end
  let(:conversation) do
    create(:conversation, account: account, contact: contact,
                          additional_attributes: { 'browser' => { 'name' => 'Chrome' }, 'referer' => 'https://example.com/?ana',
                                                   'mail_subject' => 'Ana Fictícia' },
                          custom_attributes: { 'pedido' => 'entregar na Rua das Flores Fictícias, 10' })
  end

  def message(content, **attributes)
    create(:message, account: account, inbox: conversation.inbox, conversation: conversation, content: content, sender: contact, **attributes)
  end

  def attach(record)
    record.attachments.new(account: account, file_type: :image)
          .tap { |item| item.file.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'doc.png', content_type: 'image/png') }.save!
  end

  def perform
    described_class.new(contact.reload).perform
  end

  it 'replaces the profile with neutral values and new channel IDs', :aggregate_failures do
    contact_inbox = create(:contact_inbox, contact: contact, inbox: conversation.inbox, source_id: '5511900000001')
    old_token = contact_inbox.pubsub_token

    counts = perform

    expect(contact.reload).to have_attributes(name: "Contato anonimizado ##{contact.id}", email: nil, phone_number: nil, identifier: nil,
                                              location: '', country_code: '', custom_attributes: {})
    expect(contact.additional_attributes.keys).to eq(['lgpd_anonymized_at'])
    expect(contact_inbox.reload.source_id).to start_with('lgpd-')
    expect(contact_inbox.pubsub_token).not_to eq(old_token)
    expect(counts['profile']).to eq(1)
  end

  it 'masks messages, deletes attachments and keeps the counts', :aggregate_failures do
    text = message('Sou a Ana Fictícia, CPF 123.456.789-09, fone 11 90000-0001, ana.ficticia@example.com')
    reply = message('Recebido, Ana', message_type: :outgoing, sender: admin)
    photo = message(nil)
    attach(photo)

    expect { perform }.to change(Attachment, :count).by(-1).and(not_change(Message, :count)).and(not_change { conversation.reload.status })

    expect(text.reload.content).to eq('Sou a [nome removido], CPF [documento removido], fone [telefone removido], [e-mail removido]')
    expect(reply.reload.content).to eq('Recebido, [nome removido]')
    expect(photo.reload.content).to eq('[anexo removido (LGPD)]')
    expect(conversation.reload.additional_attributes).to eq('mail_subject' => '[nome removido]')
    expect(conversation.custom_attributes).to eq('pedido' => 'entregar na [endereço removido]')
  end

  it 'masks notes, tasks, cases and AI text, deletes memories and cancels scheduled work', :aggregate_failures do
    note = create(:note, account: account, contact: contact, user: admin, content: 'Ana pediu retorno no 11 90000-0001')
    funnel = create(:crm_funnel, :with_stages, account: account)
    task = create(:crm_task, funnel: funnel, stage: funnel.stages.first, conversation: conversation, contact: contact,
                             title: 'Proposta Ana Fictícia', value_cents: 12_345)
    support_case = SupportCase.create!(conversation: conversation, title: 'Troca', details: 'Cliente Ana, CPF 123.456.789-09')
    handoff = CrmAiHandoff.create!(account: account, conversation: conversation, reason: 'customer_asked', summary: 'Ana quer falar')
    create(:crm_contact_memory, account: account, contact: contact)
    followup = create(:crm_followup_run, flow: create(:crm_followup_flow, account: account), contact: contact, conversation: conversation)
    reminder = create(:conversation_reminder, conversation: conversation, target_user: admin, note: 'Ligar para Ana')

    counts = perform

    expect(note.reload.content).to eq('[nome removido] pediu retorno no [telefone removido]')
    expect(task.reload).to have_attributes(title: 'Proposta [nome removido]', value_cents: 12_345)
    expect(support_case.reload.details).to eq('Cliente [nome removido], CPF [documento removido]')
    expect(handoff.reload.summary).to eq('[nome removido] quer falar')
    expect(CrmContactMemory.where(contact_id: contact.id)).to be_empty
    expect(followup.reload.status).to eq('cancelled')
    expect(reminder.reload).to have_attributes(status: 'cancelled', note: 'Ligar para [nome removido]')
    expect(counts).to include('notes' => 1, 'tasks' => 1, 'ai_memories' => 1, 'scheduled_cancelled' => 2)
  end

  it 'deletes a note the AI wrote while it was running', :aggregate_failures do
    anonymizer = described_class.new(contact)
    allow(anonymizer).to receive(:anonymize_calls).and_wrap_original do |original|
      create(:crm_contact_memory, :of_ai, account: account, contact: contact)
      original.call
    end

    expect(anonymizer.perform).to include('ai_memories' => 1)
    expect(CrmContactMemory.where(contact_id: contact.id)).to be_empty
  end

  it 'clears call details and the person data copies', :aggregate_failures do
    call = WhatsappVoiceCall.create!(account: account, inbox: conversation.inbox, contact: contact, provider_call_id: 'wacid.ficticio',
                                     sdp_offer: 'v=0 fictício')
    export = DataExports::CreationService.new(account: account, initiated_by: admin, type: 'person',
                                              options: { 'contact_id' => contact.id, 'time_zone' => 'America/Sao_Paulo' }).perform
    export.export_file.attach(io: StringIO.new('zip fictício'), filename: 'dados.zip')

    counts = perform

    expect(call.reload.sdp_offer).to be_nil
    expect(export.reload.export_file).not_to be_attached
    expect(export.artifacts_expired_at).to be_present
    expect(counts).to include('calls' => 1, 'copies' => 1)
  end

  context 'with a recording of a Twilio call' do
    include_context 'with Twilio voice encryption'

    it 'deletes our copy and does not copy it again', :aggregate_failures do
      sid = "RE#{SecureRandom.hex(16)}"
      call = create(:twilio_voice_call, inbox: create(:channel_twilio_voice, account: account).inbox, contact: contact, conversation: conversation,
                                        status: 'completed', recording_sid: sid)
      call.recordings.attach(io: StringIO.new('ID3'), filename: "#{sid}.mp3", content_type: 'audio/mpeg', identify: false)
      blob = call.recordings.sole.blob
      expect(Lgpd::AnonymizationPreview.new(contact).to_h).to include(calls: 1, recordings: 1)

      counts = perform_enqueued_jobs { perform }

      expect(counts).to include('calls' => 1, 'recordings' => 1)
      expect(call.reload.recordings).not_to be_attached
      expect(ActiveStorage::Blob.exists?(blob.id)).to be(false)
      expect(call.recording_wanted?(sid)).to be(false)
    end

    it 'does not copy a recording that Twilio sends later' do
      call = create(:twilio_voice_call, inbox: create(:channel_twilio_voice, account: account).inbox, contact: contact, conversation: conversation,
                                        status: 'completed')
      perform
      params = { 'RecordingStatus' => 'completed', 'RecordingSid' => "RE#{SecureRandom.hex(16)}", 'RecordingDuration' => '5' }

      expect { TwilioVoice::StatusUpdate.new(call.reload, params).recording }.not_to have_enqueued_job(TwilioVoice::RecordingDownloadJob)
    end
  end

  it 'masks the webhook audit logs and notifications of the person, and only them', :aggregate_failures do
    create(:contact_inbox, contact: contact, inbox: conversation.inbox, source_id: '5511900000001')
    body = { entry: [{ from: '5511900000001', text: 'Sou a Ana Fictícia, ana.ficticia@example.com' }] }.to_json
    inbound = InboundWebhookDelivery.create!(provider: 'whatsapp', request_data: { 'body' => body, 'ip' => '10.0.0.1' })
    other_inbound = InboundWebhookDelivery.create!(provider: 'whatsapp', request_data: { 'body' => '{"from":"5581900000009"}' })
    old_inbound = InboundWebhookDelivery.create!(provider: 'whatsapp', request_data: { 'body' => body }, created_at: 40.days.ago)
    outbound = OutboundWebhookDelivery.create!(delivery_id: 'ficticio-1', kind: 'account', account_id: account.id,
                                               request_data: { 'body' => { 'email' => 'ana.ficticia@example.com' }.to_json },
                                               attempts_data: [{ 'body' => 'ok +5511900000001' }])
    foreign_outbound = OutboundWebhookDelivery.create!(delivery_id: 'ficticio-2', kind: 'account', account_id: create(:account).id,
                                                       request_data: { 'body' => 'ana.ficticia@example.com' })
    notification = create(:notification, account: account, user: admin, primary_actor: conversation,
                                         meta: { 'nota' => 'ligar para 11 90000-0001' })

    counts = perform

    expect(inbound.reload.request_data['body']).not_to include('5511900000001', 'ana.ficticia@example.com', 'Ana Fictícia')
    expect(inbound.request_data['body']).to include('[telefone removido]', '[e-mail removido]')
    expect(other_inbound.reload.request_data['body']).to eq('{"from":"5581900000009"}')
    expect(old_inbound.reload.request_data['body']).to eq(body)
    expect(outbound.reload.request_data['body']).not_to include('ana.ficticia@example.com')
    expect(outbound.attempts_data.first['body']).to eq('ok [telefone removido]')
    expect(foreign_outbound.reload.request_data['body']).to eq('ana.ficticia@example.com')
    expect(notification.reload.meta).to eq('nota' => 'ligar para [telefone removido]')
    expect(counts['logs']).to eq(3)
  end

  it 'removes who wrote the Instagram comments, and a new reading does not bring them back', :aggregate_failures do
    inbox = create(:channel_instagram, account: account, provider_name: 'minhaloja').inbox
    create(:contact_inbox, contact: contact, inbox: inbox, source_id: 'ig-ana')
    contact.update!(additional_attributes: { 'social_profiles' => { 'instagram' => 'ana.ficticia' } })
    post = create(:instagram_post, inbox: inbox)
    root = create(:instagram_comment, instagram_post: post, from_external_id: 'other-id', username: 'ana.ficticia', text: 'Fone 11 90000-0001')
    by_id = create(:instagram_comment, instagram_post: post, from_external_id: 'ig-ana', username: 'nome.antigo')
    reply = create(:instagram_comment, instagram_post: post, parent_external_id: root.external_id, from_me: true, username: 'minhaloja',
                                       from_external_id: 'ig-loja', text: '@ana.ficticia te chamei')
    other = create(:instagram_comment, instagram_post: post, text: 'Fone 11 95555-0009')
    run = create(:instagram_comment_automation, inbox: inbox)
          .runs.create!(account: account, instagram_comment: by_id, person_external_id: 'ig-ana', needs_approval: true,
                        ai_reply: '@ana.ficticia, fale no 11 90000-0001')

    perform
    [root, reply].each do |comment|
      Instagram::Comments::Recorder.new(post: post).perform(comment.slice(:external_id, :username, :from_external_id, :text).symbolize_keys)
    end

    expect([root, by_id].map { |comment| comment.reload.username }).to eq([nil, nil])
    expect([root, by_id].map(&:from_external_id)).to all(start_with('lgpd-'))
    expect(root).to have_attributes(text: 'Fone [telefone removido]', private_repliable?: false)
    expect(run.reload).to have_attributes(person_external_id: by_id.from_external_id, error_code: 'ai_discarded',
                                          ai_reply: '@[identificador removido], fale no [telefone removido]')
    expect(reply.reload).to have_attributes(text: '@[identificador removido] te chamei', username: 'minhaloja')
    expect(other.reload).to have_attributes(username: 'maria', from_external_id: 'person-1', text: 'Fone 11 95555-0009')
  end

  it 'removes the names the person had when they commented, also when the profile is unknown', :aggregate_failures do
    inbox = create(:channel_instagram, account: account, provider_name: 'minhaloja').inbox
    create(:contact_inbox, contact: contact, inbox: inbox, source_id: 'ig-ana')
    contact.update!(name: 'Unknown (IG: ig-ana)', additional_attributes: { 'social_instagram_user_name' => 'maria' })
    post = create(:instagram_post, inbox: inbox)
    answers = %w[maria.fic bia].map do |username|
      root = create(:instagram_comment, instagram_post: post, from_external_id: 'ig-ana', username: username)
      create(:instagram_comment, instagram_post: post, parent_external_id: root.external_id, from_me: true, text: "@#{username} chamamos no direct")
    end
    without_id = create(:instagram_comment, instagram_post: post, from_external_id: nil, username: 'maria.fic')

    perform

    expect(answers[0].reload.text).to eq('@[identificador removido] chamamos no direct')
    expect(answers[1].reload.text).to eq('[identificador removido] chamamos no direct')
    expect(without_id.reload.username).to be_nil
  end

  it 'works with social profiles in any shape', :aggregate_failures do
    ['@fulana', ['@fulana'], nil].each do |profiles|
      person = create(:contact, account: account, name: 'Fulana Fictícia', additional_attributes: { 'social_profiles' => profiles })

      described_class.new(person).perform

      expect(person.reload.name).not_to include('Fulana')
    end
  end

  it 'masks what the Equipe de IA kept about the person', :aggregate_failures do
    thread = CrmAiTeamThread.create!(account: account, user: admin)
    linked = CrmAiTeamActivity.create!(account: account, agent_kind: 'analyst', kind: 'note', status: 'done', conversation_id: conversation.id,
                                       summary: "Ana Fictícia pediu retorno #{'x' * 470}", payload: { 'fone' => '11 90000-0001' })
    by_text = CrmAiTeamActivity.create!(account: account, agent_kind: 'prospector', kind: 'action', status: 'done',
                                        summary: 'Lead novo', result: { 'email' => 'ana.ficticia@example.com' })
    other = CrmAiTeamActivity.create!(account: account, agent_kind: 'analyst', kind: 'note', status: 'done', summary: 'CPF 123.456.789-09')
    chat = CrmAiTeamMessage.create!(account: account, thread_id: thread.id, role: 'assistant', content: 'Ligar para +5511900000001')

    perform

    expect(linked.reload.summary).to start_with('[nome removido] pediu retorno')
    expect(linked.summary.length).to be <= CrmAiTeamActivity::SUMMARY_LENGTH
    expect(linked.payload).to eq('fone' => '[telefone removido]')
    expect(by_text.reload.result).to eq('email' => '[e-mail removido]')
    expect(other.reload.summary).to eq('CPF 123.456.789-09')
    expect(chat.reload.content).to eq('Ligar para [telefone removido]')
  end

  it 'masks what the AI wrote about what is left to do in the conversation', :aggregate_failures do
    analysis = CrmAiConversationAnalysis.create!(account: account, conversation: conversation, situation: 'needs_reply',
                                                 reason: 'Ana Fictícia espera o orçamento.', next_step: "Ligar para +5511900000001 #{'x' * 370}")

    perform

    expect(analysis.reload.reason).to eq('[nome removido] espera o orçamento.')
    expect(analysis.next_step).to start_with('Ligar para [telefone removido]')
    expect(analysis.next_step.length).to be <= CrmAiConversationAnalysis::NEXT_STEP_CHARS
    expect(analysis.situation).to eq('needs_reply')
  end

  it 'refuses the AI actions waiting for approval and masks what they would send', :aggregate_failures do
    tool = create(:crm_ai_tool, :action, account: account)
    approval = CrmAiActionApproval.create!(account: account, conversation: conversation, crm_ai_tool: tool, label: tool.name,
                                           arguments: { 'reason' => 'Ana Fictícia quer cancelar' })

    perform

    expect(approval.reload).to have_attributes(status: 'refused', arguments: { 'reason' => '[nome removido] quer cancelar' })
  end

  it 'does not touch another contact or another account', :aggregate_failures do
    other_contact = create(:contact, account: account, name: 'Bruno Teste')
    other_conversation = create(:conversation, account: account, contact: other_contact)
    other_message = create(:message, account: account, inbox: other_conversation.inbox, conversation: other_conversation,
                                     content: 'CPF 123.456.789-09')
    foreign = create(:contact, name: 'Ana Fictícia', email: 'ana.ficticia@example.com')
    foreign_note = create(:note, account: foreign.account, contact: foreign, user: create(:user, account: foreign.account), content: 'Ana')

    perform

    expect(other_contact.reload.name).to eq('Bruno Teste')
    expect(other_message.reload.content).to eq('CPF 123.456.789-09')
    expect(foreign.reload).to have_attributes(name: 'Ana Fictícia', email: 'ana.ficticia@example.com')
    expect(foreign_note.reload.content).to eq('Ana')
  end

  it 'can run again on a run cut short without changing more' do
    message('Sou a Ana Fictícia')
    perform
    first = Message.where(conversation_id: conversation.id).pluck(:content)

    perform

    expect(Message.where(conversation_id: conversation.id).pluck(:content)).to eq(first)
  end
end

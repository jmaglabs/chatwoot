require 'rails_helper'

RSpec.describe ActivityLog::Timeline do
  let(:account) { create(:account) }
  let(:ana) { create(:user, account: account, role: :administrator, name: 'Ana', display_name: 'Ana') }
  let(:bia) { create(:user, account: account, role: :agent, name: 'Bia', display_name: 'Bia') }
  let(:conversation) { create(:conversation, account: account) }
  let(:ai_agent) { create(:crm_ai_agent, account: account, name: 'Clara') }

  def timeline(**)
    described_class.new(account, period: 2.days.ago..1.minute.from_now, **)
  end

  def rows(**)
    timeline(**).rows
  end

  def kinds(**)
    rows(**).pluck(:kind)
  end

  def message(sender, **)
    create(:message, account: account, conversation: conversation, inbox: conversation.inbox, message_type: :outgoing, sender: sender, **)
  end

  def call(**)
    WhatsappVoiceCall.create!(account: account, inbox: conversation.inbox, conversation: conversation, provider_call_id: SecureRandom.hex, **)
  end

  it 'says who answered, edited or deleted the answer of a Google review, and when Google did not confirm it' do
    { 'replied' => true, 'edited' => false, 'deleted' => true }.each_with_index do |(kind, confirmed), index|
      GoogleBusinessReviewEvent.create!(account: account, user: ana, kind: kind, confirmed: confirmed, profile_title: 'Padaria',
                                        created_at: (3 - index).hours.ago)
    end

    list = rows(type: 'social')
    expect(list.pluck(:kind)).to eq(%w[google_review_deleted google_review_edited google_review_replied])
    expect(list.second).to include(actor: hash_including(name: 'Ana'), data: { profile_title: 'Padaria', confirmed: false })
  end

  it 'says who approved or refused what the AI wrote for a Google review, and when the AI answered by itself' do
    { 'approved' => ana, 'refused' => bia, 'ai_replied' => nil }.each_with_index do |(kind, user), index|
      GoogleBusinessReviewEvent.create!(account: account, user: user, kind: kind, profile_title: 'Padaria', created_at: (3 - index).hours.ago)
    end

    list = rows(type: 'social')
    expect(list.pluck(:kind)).to eq(%w[google_review_ai_replied google_review_refused google_review_approved])
    expect(list.map { |item| item[:actor][:type] }).to eq(%w[ai person person])
    expect(rows(who: 'ai').pluck(:kind)).to eq(%w[google_review_ai_replied])
  end

  it 'puts what people and the AI did in one list, newest first' do
    travel_to(4.hours.ago) { message(ana, content: 'segredo do cliente') }
    travel_to(3.hours.ago) { create(:crm_ai_run, conversation: conversation, crm_ai_agent: ai_agent) }
    travel_to(2.hours.ago) { create(:crm_ai_background_run, account: account, kind: 'daily_audit', details: { conversations: 3, calls: 2 }) }
    travel_to(1.hour.ago) { create(:note, account: account, user: bia, contact: conversation.contact, content: 'segredo da nota') }

    list = rows.reject { |row| row[:type] == 'settings' || row[:kind] == 'conversation_event' }

    expect(list.map { |row| [row[:type], row[:kind], row[:actor][:type], row[:actor][:name]] }).to eq(
      [%w[sales contact_note person Bia], ['ai_work', 'ai_background', 'ai', nil],
       %w[service ai_replied ai Clara], %w[service message_sent person Ana]]
    )
    expect(list.second[:data]).to include(work: 'daily_audit', conversations: 3, calls: 2)
    expect(list.last[:data]).to include(conversation_id: conversation.display_id, contact_name: conversation.contact.name)
    expect(list.to_json).not_to include('segredo')
  end

  it 'does not tell what was written in a note to the AI' do
    { note: 'segredo da nota', schedule: 'Resumo do dia' }.each do |kind, summary|
      CrmAiTeamActivity.create!(account: account, agent_kind: 'assistant', kind: kind, status: 'done', user: bia, summary: summary)
    end

    list = rows(type: 'ai_work')
    expect(list.pluck(:kind)).to contain_exactly('ai_team_note', 'ai_team_schedule')
    expect(list.filter_map { |row| row[:data][:summary] }).to eq(['Resumo do dia'])
    expect(list.pluck(:data)).to all(include(asked_by: 'Bia'))
  end

  it 'answers every type for every choice of who' do
    ['people', 'ai', 'automation', "user-#{ana.id}", "agent-#{ai_agent.id}"].product([nil, *described_class::TYPES.keys]).each do |who, type|
      expect { rows(who: who, type: type, query: 'ana') }.not_to raise_error
    end
  end

  it 'keeps other accounts and other periods out' do
    create(:note, user: ana)
    travel_to(3.days.ago) { create(:note, account: account, user: ana, contact: conversation.contact) }

    expect(kinds(type: 'sales')).to be_empty
  end

  it 'goes through every row once, also with several at the same time' do
    stub_const("#{described_class}::PER_PAGE", 2)
    moment = Time.zone.at(1.hour.ago.to_i, 123_456, :usec)
    notes = create_list(:note, 3, account: account, user: ana, contact: conversation.contact)
    Note.where(id: notes).update_all(created_at: moment) # rubocop:disable Rails/SkipsModelValidations
    messages = Array.new(2) { message(ana) }
    Message.where(id: messages).update_all(created_at: moment) # rubocop:disable Rails/SkipsModelValidations

    ids = []
    cursor = nil
    loop do
      page = timeline(who: "user-#{ana.id}", cursor: cursor)
      ids.concat(page.rows.reject { |row| row[:type] == 'settings' }.pluck(:id))
      break if (cursor = page.next_cursor).nil?
    end

    expect(ids).to match_array(notes.map { |note| "contact_note-#{note.id}" } + messages.map { |item| "message-#{item.id}" })
  end

  it 'ignores a broken cursor, type or person' do
    create(:note, account: account, user: ana, contact: conversation.contact)

    expect(kinds(cursor: '1; DROP', type: 'other', who: 'user-x')).to include('contact_note')
  end

  describe 'who' do
    it 'tells people, the AI and automations apart' do
      message(ana)
      message(bia, private: true)
      message(ana, content_attributes: { external_echo: true }).update_columns(sender_id: nil, sender_type: nil) # rubocop:disable Rails/SkipsModelValidations
      create(:crm_ai_run, conversation: conversation, crm_ai_agent: ai_agent, outcome: 'not_sent', problem: 'provider_error')

      expect(kinds(type: 'service', who: "user-#{ana.id}")).to eq(['message_sent'])
      expect(kinds(type: 'service', who: 'people')).to include('note_added', 'message_sent', 'message_sent_on_phone')
      expect(kinds(type: 'service', who: "agent-#{ai_agent.id}")).to eq(['ai_not_sent'])
      expect(kinds(type: 'service', who: 'ai')).to eq(['ai_not_sent'])
      expect(kinds(type: 'service', who: 'automation')).not_to include('ai_not_sent', 'message_sent')
    end

    it 'reads a card moved by the AI from its action' do
      funnel = create(:crm_funnel, :with_stages, account: account)
      task = travel_to(2.hours.ago) { create(:crm_task, funnel: funnel, conversation: conversation) }
      travel_to(1.hour.ago) do
        task.update!(stage: funnel.stages.second)
        CrmAiActionEvent.create!(account: account, conversation_id: conversation.id, crm_ai_agent_id: ai_agent.id, action: 'move_card')
      end

      expect(rows(type: 'sales').map { |row| [row[:kind], row[:actor][:type]] }).to eq([%w[task_moved ai], %w[task_created automation]])
      expect(kinds(type: 'sales', who: 'ai')).to eq(['task_moved'])
      expect(kinds(type: 'sales', who: 'automation')).to eq(['task_created'])
    end

    it 'has the cases, their steps and what the AI opened' do
      opened = SupportCase.create!(conversation: conversation, title: 'Troca', details: 'Confirmar', opened_by: ana)
      SupportCase.create!(conversation: create(:conversation, account: account), title: 'Prazo', details: 'Confirmar', crm_ai_agent: ai_agent)
      opened.events.create!(kind: 'done', user: bia, content: 'Feito')

      expect(rows(type: 'service', who: 'ai').map { |row| row[:data][:title] }).to eq(['Prazo'])
      expect(kinds(type: 'service', who: "user-#{ana.id}")).to include('case_opened')
      expect(kinds(type: 'service', who: "user-#{bia.id}")).to include('case_done')
    end

    it 'has the decision of a person about a suggestion of the AI' do
      create(:crm_knowledge_suggestion, account: account, title: 'Trocas', status: 'rejected', reviewed_by: ana, reviewed_at: Time.current)

      expect(rows(type: 'ai_work', who: 'people').first).to include(kind: 'suggestion_rejected', data: include(title: 'Trocas'))
    end
  end

  describe 'calls' do
    it 'has each ended call once, with who talked' do
      line = create(:message, account: account, conversation: conversation, inbox: conversation.inbox, message_type: :activity, content: 'Ligação')
      call(status: 'completed', agent: bia, message: line)
      call(status: 'missed')
      call(status: 'ringing')

      expect(rows(type: 'calls').map { |row| [row[:data][:status], row[:actor]&.dig(:name)] }).to eq([['missed', nil], %w[completed Bia]])
      expect(rows(type: 'service').pluck(:id)).not_to include("event-#{line.id}")
    end
  end

  describe 'settings' do
    it 'has the audit log, with its search' do
      Current.user = ana
      create(:team, account: account, name: 'suporte')
      create(:label, account: account, title: 'vip')

      Audited::Audit.where(auditable_type: 'Team').update_all(user_id: ana.id, user_type: 'User') # rubocop:disable Rails/SkipsModelValidations
      found = rows(type: 'settings', records: ['Team'], who: 'people')

      expect(found.map { |row| row[:data][:audit].slice(:auditable_type, :action) }).to eq([{ auditable_type: 'Team', action: 'create' }])
      expect(found.first[:actor]).to include(type: 'person', name: 'Ana')
      expect(rows(type: 'settings', query: 'suporte').size).to eq(1)
    ensure
      Current.reset
    end

    it 'has only what was deleted under deletions, with the name of what is gone' do
      label = create(:label, account: account, title: 'vip')
      AuditLogs::Recorder.with_actor(ana, nil) do
        create(:label, account: account, title: 'fica')
        label.destroy!
      end

      found = rows(type: 'deletions')

      expect(found.map { |row| [row[:actor][:name], row[:data][:audit][:action], row[:data][:audit][:names]] })
        .to eq([['Ana', 'destroy', { record: 'vip' }]])
    end
  end
end

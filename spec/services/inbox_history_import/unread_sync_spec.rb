require 'rails_helper'

# Fictitious data only ("[TESTE]"): no real customer, number or message.
RSpec.describe InboxHistoryImport::UnreadSync do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:agent) { create(:user, account: account, name: '[TESTE] Atendente') }
  let(:imported_at) { Time.zone.parse('2026-12-25T01:00:00Z') }
  let(:items) { [] }
  let(:three) { [['m1', '2026-12-20T10:00:00Z'], ['m2', '2026-12-20T10:05:00Z'], ['m3', '2026-12-20T10:07:00Z']] }
  let(:source) do
    list = items
    Class.new do
      define_method(:each_unread) { |&block| list.each(&block) }
    end.new
  end

  # A conversation as the import leaves it: seen when copied, customer messages from the source with their ids.
  def imported(external_id, status: :resolved, assignee: nil, incoming: [])
    conversation = create(:conversation, account: account, inbox: inbox, assignee: assignee)
    incoming.each_with_index do |(id, at), index|
      message = create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :incoming,
                                 content: "[TESTE] mensagem #{index}")
      message.update_columns(created_at: Time.zone.parse(at), # rubocop:disable Rails/SkipsModelValidations
                             additional_attributes: { 'import' => { 'source' => InboxHistoryImport::SOURCE, 'external_id' => id } })
    end
    conversation.update_columns( # rubocop:disable Rails/SkipsModelValidations
      identifier: "#{InboxHistoryImport::SOURCE}:#{external_id}", status: Conversation.statuses[status],
      agent_last_seen_at: imported_at, assignee_last_seen_at: assignee && imported_at,
      additional_attributes: { 'import' => { 'source' => InboxHistoryImport::SOURCE, 'external_id' => external_id } }
    )
    conversation.reload
  end

  def sync(apply:)
    described_class.new(account: account, inbox: inbox, source: source, apply: apply).perform
  end

  it 'only shows in a dry run: nothing changes' do
    conversation = imported('c1', incoming: three)
    items << { 'conversa_id' => 'c1', 'nao_lidas' => 2, 'primeira_nao_lida_id' => 'm2' }

    result = sync(apply: false)

    expect(result).to include('aplicado' => false, 'v3_conversas' => 1, 'v3_mensagens' => 2, 'chatwoot_antes' => 0,
                              'a_corrigir' => 1, 'nada_perdido' => false)
    expect(conversation.reload).to have_attributes(status: 'resolved', agent_last_seen_at: imported_at)
  end

  it 'puts the seen time just before the first unread message and opens a resolved conversation' do
    conversation = imported('c1', assignee: agent, incoming: three)
    items << { 'conversa_id' => 'c1', 'nao_lidas' => 2, 'primeira_nao_lida_id' => 'm2' }

    result = sync(apply: true)

    conversation.reload
    expect(conversation.status).to eq('open')
    expect(conversation.unread_incoming_messages.size).to eq(2)
    expect(conversation.agent_last_seen_at).to eq(conversation.assignee_last_seen_at)
    expect(conversation.additional_attributes.dig('import', 'nao_lidas')).to include(
      'v3' => 2, 'antes' => include('status' => 'resolved', 'agent_last_seen_at' => imported_at.iso8601(6))
    )
    expect(result).to include('visto_ajustado' => 1, 'reabertas' => { 'resolved' => 1 }, 'chatwoot_depois' => 1,
                              'divergentes' => [], 'nada_perdido' => true)
  end

  it 'counts from the end when the source sends no id, and opens a snoozed conversation' do
    conversation = imported('c1', status: :snoozed, incoming: three)
    conversation.update_columns(snoozed_until: 1.day.from_now) # rubocop:disable Rails/SkipsModelValidations
    items << { 'conversa_id' => 'c1', 'nao_lidas' => 1, 'primeira_nao_lida_id' => nil }

    sync(apply: true)

    expect(conversation.reload).to have_attributes(status: 'open', snoozed_until: nil)
    expect(conversation.unread_incoming_messages.size).to eq(1)
  end

  it 'reports, by source id, what is missing here or does not match, and what is unread only here' do
    imported('c1', status: :open, incoming: [['m1', '2026-12-20T10:00:00Z']])
    live = imported('c9', status: :open, incoming: [['m9', '2026-12-20T10:00:00Z']])
    live.update_columns(agent_last_seen_at: Time.zone.parse('2026-12-19T00:00:00Z')) # rubocop:disable Rails/SkipsModelValidations
    items << { 'conversa_id' => 'c1', 'nao_lidas' => 4 } << { 'conversa_id' => 'c404', 'nao_lidas' => 1 } <<
      { 'conversa_id' => 'c2', 'nao_lidas' => 0 }

    result = sync(apply: true)

    expect(result['ausentes']).to eq(['c404'])
    expect(result['divergentes']).to eq([{ 'conversa' => 'c1', 'v3' => 4, 'chatwoot' => 1 }])
    expect(result['so_no_chatwoot']).to eq(['c9'])
    expect(result['v3_conversas']).to eq(2)
    expect(result['nada_perdido']).to be(false)
  end

  it 'leaves as it is a conversation whose first unread message is not copied yet, or that was answered here' do
    late = imported('c1', incoming: three)
    answered = imported('c2', incoming: three)
    create(:message, conversation: answered, account: account, inbox: inbox, message_type: :outgoing, sender: agent,
                     content: '[TESTE] resposta').update_columns(created_at: Time.zone.parse('2026-12-21T09:00:00Z')) # rubocop:disable Rails/SkipsModelValidations
    items << { 'conversa_id' => 'c1', 'nao_lidas' => 1, 'primeira_nao_lida_id' => 'm4' } <<
      { 'conversa_id' => 'c2', 'nao_lidas' => 1, 'primeira_nao_lida_id' => 'm3' }

    result = sync(apply: true)

    expect(result).to include('falta_copiar' => ['c1'], 'respondidas_aqui' => ['c2'], 'nada_perdido' => false)
    expect(result.values_at('ausentes', 'divergentes')).to all(be_empty)
    expect([late.reload.status, answered.reload.status]).to eq(%w[resolved resolved])
    expect(answered.agent_last_seen_at).to eq(imported_at)
  end

  it 'lists as divergent a conversation whose read and unread messages have the same time' do
    imported('c1', incoming: [['m1', '2026-12-20T10:00:00Z'], ['m2', '2026-12-20T10:00:00Z']])
    items << { 'conversa_id' => 'c1', 'nao_lidas' => 1, 'primeira_nao_lida_id' => 'm2' }

    expect(sync(apply: true)['divergentes']).to eq([{ 'conversa' => 'c1', 'v3' => 1, 'chatwoot' => 2 }])
  end

  it 'leaves alone what is already right and keeps the first "before" on a second run' do
    conversation = imported('c1', incoming: three)
    items << { 'conversa_id' => 'c1', 'nao_lidas' => 2, 'primeira_nao_lida_id' => 'm2' }
    sync(apply: true)
    first = conversation.reload.attributes.slice('status', 'agent_last_seen_at', 'additional_attributes')

    result = sync(apply: true)

    expect(result).to include('ja_certas' => 1, 'visto_ajustado' => 0, 'reabertas' => {}, 'nada_perdido' => true)
    expect(conversation.reload.attributes.slice('status', 'agent_last_seen_at', 'additional_attributes')).to eq(first)
  end

  it 'never undoes on a later run what an agent did here: read, resolved or snoozed' do
    read = imported('c1', incoming: three)
    resolved = imported('c2', incoming: three)
    untouched = imported('c3', incoming: three)
    items << { 'conversa_id' => 'c1', 'nao_lidas' => 2, 'primeira_nao_lida_id' => 'm2' } <<
      { 'conversa_id' => 'c2', 'nao_lidas' => 2, 'primeira_nao_lida_id' => 'm2' } <<
      { 'conversa_id' => 'c3', 'nao_lidas' => 2, 'primeira_nao_lida_id' => 'm2' }
    sync(apply: true)
    read.update_columns(agent_last_seen_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
    resolved.update_columns(status: Conversation.statuses[:resolved]) # rubocop:disable Rails/SkipsModelValidations
    after_agent = [read, resolved, untouched].map { |conversation| conversation.reload.attributes }

    result = sync(apply: true)

    expect(result).to include('lidas_aqui' => %w[c1 c2], 'ja_certas' => 1, 'visto_ajustado' => 0, 'reabertas' => {},
                              'nada_perdido' => true)
    expect([read, resolved, untouched].map { |conversation| conversation.reload.attributes }).to eq(after_agent)
    expect(sync(apply: false)).to include('lidas_aqui' => %w[c1 c2], 'a_corrigir' => 0)
  end

  it 'marks what is already right, so a later read here is seen as one' do
    conversation = imported('c1', status: :open, incoming: three)
    conversation.update_columns(agent_last_seen_at: Time.zone.parse('2026-12-20T10:01:00Z')) # rubocop:disable Rails/SkipsModelValidations
    items << { 'conversa_id' => 'c1', 'nao_lidas' => 2, 'primeira_nao_lida_id' => 'm2' }

    expect(sync(apply: true)).to include('ja_certas' => 1, 'visto_ajustado' => 0)
    conversation.update_columns(agent_last_seen_at: Time.current) # rubocop:disable Rails/SkipsModelValidations

    expect(sync(apply: true)).to include('lidas_aqui' => ['c1'], 'ja_certas' => 0)
    expect(conversation.reload.unread_incoming_messages.size).to eq(0)
  end

  it 'moves the cached counts of the menus only for the conversations it changed' do
    changed = imported('c1', incoming: three)
    right = imported('c2', status: :open, incoming: three)
    right.update_columns(agent_last_seen_at: Time.zone.parse('2026-12-20T10:01:00Z')) # rubocop:disable Rails/SkipsModelValidations
    items << { 'conversa_id' => 'c1', 'nao_lidas' => 2, 'primeira_nao_lida_id' => 'm2' } <<
      { 'conversa_id' => 'c2', 'nao_lidas' => 2, 'primeira_nao_lida_id' => 'm2' }
    allow(Conversations::UnreadCounts::Notifier).to receive(:new).and_call_original
    allow(Conversations::UnreadCounts::FilteredCountInvalidator).to receive(:new).and_call_original

    sync(apply: false)
    expect(Conversations::UnreadCounts::Notifier).not_to have_received(:new)

    sync(apply: true)
    expect(Conversations::UnreadCounts::Notifier).to have_received(:new).once
    expect(Conversations::UnreadCounts::Notifier).to have_received(:new).with(have_attributes(id: changed.id, status: 'open'))
    expect(Conversations::UnreadCounts::FilteredCountInvalidator).to have_received(:new).with(account).once

    sync(apply: true)
    expect(Conversations::UnreadCounts::Notifier).to have_received(:new).once
  end

  it 'puts an opened conversation in the cached unread count of its inbox' do
    account.enable_features!('conversation_unread_counts')
    Conversations::UnreadCounts::Store.mark_base_ready!(account.id)
    conversation = imported('c1', incoming: three)
    items << { 'conversa_id' => 'c1', 'nao_lidas' => 2, 'primeira_nao_lida_id' => 'm2' }
    key = Conversations::UnreadCounts::Store.inbox_key(account.id, inbox.id)

    expect { sync(apply: true) }.to change { Conversations::UnreadCounts::Store.counts_for_keys([key])[key] }.from(0).to(1)
    expect(Conversations::UnreadCounts::Store.memberships_for_keys([key], conversation.id)).to eq(key => true)
  ensure
    Conversations::UnreadCounts::Store.clear_account!(account.id)
  end

  it 'never touches a conversation of another inbox' do
    other = create(:conversation, account: account, inbox: create(:inbox, account: account))
    other.update_columns(identifier: "#{InboxHistoryImport::SOURCE}:c1", status: Conversation.statuses[:resolved]) # rubocop:disable Rails/SkipsModelValidations
    items << { 'conversa_id' => 'c1', 'nao_lidas' => 1 }

    expect(sync(apply: true)['ausentes']).to eq(['c1'])
    expect(other.reload.status).to eq('resolved')
  end

  it 'reads the list of the number from a file of the source, and stops on a number that is not in it' do
    conversation = imported('c1', incoming: three)
    file = Tempfile.new(['nao_lidas', '.jsonl'])
    file.write([{ 'numero' => '+5521900000099', 'itens' => [] },
                { 'numero' => inbox.channel.try(:phone_number) || '+5521900000001', 'total_conversas' => 1, 'proximo_cursor' => nil,
                  'itens' => [{ 'conversa_id' => 'c1', 'nao_lidas' => 2, 'primeira_nao_lida_id' => 'm2' }] }].map(&:to_json).join("\n"))
    file.flush
    phone = inbox.channel.try(:phone_number) || '+5521900000001'

    result = described_class.new(account: account, inbox: inbox, apply: true,
                                 source: InboxHistoryImport::Sources::UnreadFile.new(file.path, phone)).perform

    expect(result).to include('v3_conversas' => 1, 'nada_perdido' => true)
    expect(conversation.reload.unread_incoming_messages.size).to eq(2)
    expect { InboxHistoryImport::Sources::UnreadFile.new(file.path, '+5521900000077').each_unread { nil } }
      .to raise_error(ArgumentError, /fora do arquivo/)
  ensure
    file&.close!
  end

  describe 'a cut line in the file of the source' do
    let(:phone) { '+5521900000001' }
    let(:item) { { 'conversa_id' => 'c1', 'nao_lidas' => 2, 'primeira_nao_lida_id' => 'm2' } }

    def file_with(line)
      file = Tempfile.new(['nao_lidas', '.jsonl'])
      file.write({ 'numero' => phone, 'itens' => [item] }.merge(line).to_json)
      file.flush
      file
    end

    [
      [{ 'total_conversas' => 1, 'proximo_cursor' => 'abc' }, /proximo_cursor/],
      [{ 'total_conversas' => 2, 'proximo_cursor' => nil }, /total_conversas 2, itens 1/],
      [{ 'proximo_cursor' => nil }, /total_conversas nil/]
    ].each do |line, message|
      it "stops before any change (#{line.to_json})" do
        conversation = imported('c1', incoming: three)
        file = file_with(line)
        source = InboxHistoryImport::Sources::UnreadFile.new(file.path, phone)

        expect { described_class.new(account: account, inbox: inbox, source: source, apply: true).perform }
          .to raise_error(InboxHistoryImport::Sources::UnreadFile::Invalid, message)
        expect(conversation.reload).to have_attributes(status: 'resolved', agent_last_seen_at: imported_at)
      ensure
        file&.close!
      end
    end
  end
end

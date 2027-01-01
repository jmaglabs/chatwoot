require 'rails_helper'

# The limits of the agents that act alone hold with requests at the same moment.
# The AI is a double and Serper is simulated with WebMock: no paid call, nothing sent.
RSpec.describe CrmAiTeamAgent, '.one_at_a_time' do
  include_context 'with CRM AI account key encryption'

  # Each request needs its own committed transaction, as two people have.
  self.use_transactional_tests = false

  let(:account) { create(:account) }
  let(:user) { create(:user, account: account, role: :administrator) }
  let(:client) { instance_double(Crm::Ai::Client) }

  before do
    ActiveJob::Base.queue_adapter = :test
    allow(Crm::AiTeam).to receive_messages(client: client, provider_for: instance_double(Crm::Ai::AccountProvider))
    allow(client).to receive(:blocked_reason).and_return(nil)
    user
  end

  after do
    ActiveRecord::Base.with_connection do |connection|
      connection.truncate_tables(*(connection.tables - %w[schema_migrations ar_internal_metadata]))
    end
  end

  def allow_alone(kind, autonomy:)
    described_class.create!(account: account, kind: kind, autonomy: autonomy, business_hours_only: false, daily_limit: 1)
  end

  # Runs `second` while a first request of the same agent wrote what counts and has not finished yet.
  def while_first_is_writing(kind, first, second)
    request = nil
    described_class.one_at_a_time(account, kind) do
      first.call
      request = in_another_connection(second)
      wait_until_done_or_waiting(request)
    end
    request.value
  end

  # The test keys of the encryption belong to the thread of the example.
  def in_another_connection(work)
    keys = ActiveRecord::Encryption.key_provider
    Thread.new do
      ActiveRecord::Base.connection_pool.with_connection do
        ActiveRecord::Encryption.with_encryption_context(key_provider: keys) { work.call }
      end
    end
  end

  def wait_until_done_or_waiting(request)
    waiting = "SELECT COUNT(*) FROM pg_locks WHERE locktype = 'advisory' AND NOT granted"
    200.times do
      break if request.join(0.05)
      break if ActiveRecord::Base.uncached { ActiveRecord::Base.connection.select_value(waiting) }.positive?
    end
  end

  def answer(agent, text)
    agent.new(account: account, user: user).answer(text, history: [])
  end

  def qualified_lead(name, phone, **qualifier)
    create(:contact, account: account, name: name, contact_type: :lead, phone_number: phone,
                     additional_attributes: { 'qualifier' => { 'score' => 90, 'temperature' => 'hot' }.merge(qualifier.stringify_keys) })
  end

  it 'makes the Criador de agentes propose instead of saving past the limit' do
    allow_alone('builder', autonomy: 'limited')
    create(:crm_ai_provider_key, account: account)
    sales = create(:crm_ai_agent, account: account, name: '[TESTE] Vendas', instructions: 'Linha A')
    changes = { mode: 'adjust', agent_id: sales.id, changes: { instructions: 'Linha B' } }.to_json
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: changes, usage: nil))
    first = lambda do
      CrmAiTeamActivity.create!(account: account, agent_kind: 'builder', kind: 'action', status: 'done', user: user, summary: 'Pedido')
    end

    reply = while_first_is_writing('builder', first, -> { answer(Crm::AiTeam::Agents::Builder, 'Ajuste o agente [TESTE] Vendas') })

    expect(reply).to have_attributes(activity_kind: 'proposal', activity_status: 'proposed')
    expect(sales.reload.draft).to be_blank
  end

  it 'makes the Prospector propose instead of creating past the limit' do
    allow_alone('prospector', autonomy: 'auto')
    create(:crm_ai_web_search_key, account: account, provider: 'serper', api_key: 'fixture-serper-key-1234')
    places = [{ title: '[TESTE] Clínica 2', phoneNumber: '(21) 96677-7002', cid: 'cid2' }]
    stub_request(:post, 'https://google.serper.dev/places').to_return(status: 200, body: { places: places }.to_json)
    first = -> { CrmLeadMark.mark_by_prospector!(create(:contact, account: account), '[TESTE] Busca') }

    reply = while_first_is_writing('prospector', first, -> { answer(Crm::AiTeam::Agents::Prospector, 'Ache 1 clínica em Niterói') })

    expect(reply).to have_attributes(activity_kind: 'proposal', activity_status: 'proposed')
    expect(Contact.where(account: account).count).to eq(1)
  end

  it 'makes the Qualificador propose instead of saving past the limit' do
    allow_alone('qualifier', autonomy: 'auto')
    found = create(:contact, account: account, name: '[TESTE] Nova', contact_type: :lead)
    score = { score: 81, segment: 'Odontologia', summary: 'Clínica.', reason: 'Perfil.' }.to_json
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: score, usage: nil))
    first = -> { qualified_lead('[TESTE] Antes', '+5521966777001', qualified_at: Time.current.utc.iso8601) }

    reply = while_first_is_writing('qualifier', first, -> { answer(Crm::AiTeam::Agents::Qualifier, 'Qualifique os leads') })

    expect(reply).to have_attributes(activity_kind: 'proposal', activity_status: 'proposed')
    expect(found.reload.additional_attributes).not_to have_key('qualifier')
  end

  it 'holds the first contact back past the limit of the day' do
    allow_alone('qualifier', autonomy: 'suggest')
    channel = create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
    template = { 'inbox_id' => channel.inbox.id, 'name' => 'primeiro_contato', 'language' => 'pt_BR', 'category' => 'MARKETING',
                 'body' => 'Olá {{1}}! Responda SAIR para não receber mais.', 'variable' => '1' }
    one = qualified_lead('[TESTE] Um', '+5521966777001')
    two = qualified_lead('[TESTE] Dois', '+5521966777002')
    send_to = lambda do |lead|
      Crm::AiTeam::Qualifier::FirstContact.new(account).send!(template, [{ 'contact_id' => lead.id }], sender: user)
    end

    result = while_first_is_writing('qualifier', -> { send_to.call(one) }, -> { send_to.call(two) })

    expect(result).to include('queued' => 0, 'skipped' => { 'daily_limit' => 1 })
    expect(CrmOutboundMessage.where(account_id: account.id).count).to eq(1)
  end
end

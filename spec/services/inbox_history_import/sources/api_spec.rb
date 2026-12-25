require 'rails_helper'

# The fixture is the fictitious example of the API contract (no real person, phone or text).
RSpec.describe InboxHistoryImport::Sources::Api do
  let(:base) { 'https://v3.example.com/api/v1/exportacao/inbox' }
  let(:example) { JSON.parse(Rails.root.join('spec/fixtures/files/inbox_history_import/api_example.json').read) }
  let(:waits) { [] }
  let(:now) { [Time.zone.parse('2026-12-23T12:00:00Z')] }
  let(:sleeper) do
    lambda { |seconds|
      waits << seconds
      now[0] += seconds
    }
  end
  let(:pace) { InboxHistoryImport::Pace.new(name: "teste-#{SecureRandom.hex(6)}", clock: -> { now[0] }, sleeper: sleeper) }
  let(:api) do
    described_class.new(base_url: base, token: 'token-teste', phone_number: '+552100000001',
                        sleeper: sleeper, clock: -> { now[0] }, pace: pace)
  end
  let(:headers) { { 'Content-Type' => 'application/json' } }
  let(:agent) { 'ChatwootImportador/1.0' }
  let(:pdf) { { status: 200, body: '%PDF-1.4 teste', headers: { 'Content-Type' => 'application/pdf' } } }

  before do
    allow(Resolv).to receive(:getaddresses).and_call_original
    allow(Resolv).to receive(:getaddresses).with('v3.example.com').and_return(['93.184.216.34'])
  end

  # The firewall of the source blocks the whole address for 30 minutes on a call with the default agent of
  # an HTTP library or with none: every call of every example here must carry the agent of the importer.
  # rubocop:disable RSpec/ExpectInHook -- the check must run after every example of the file
  after do
    Redis::Alfred.with { |conn| conn.keys("INBOX_HISTORY_IMPORT::PACE::#{pace.name}::*").each { |key| conn.del(key) } }
    agents = WebMock::RequestRegistry.instance.requested_signatures.hash.keys.map { |request| request.headers.to_h['User-Agent'] }
    expect(agents).to all(eq(agent))
  end
  # rubocop:enable RSpec/ExpectInHook

  def stub_json(path, body, query: hash_including({}))
    stub_request(:get, "#{base}#{path}").with(query: query, headers: { 'Authorization' => 'Bearer token-teste' })
                                        .to_return(status: 200, body: body.to_json, headers: headers)
  end

  def stub_example
    stub_json('/totais', example['GET /totais'], query: { numero: '+552100000001' })
    stub_json('/conversas', example['GET /conversas'], query: { numero: '+552100000001', limite: '50' })
    %w[900001 900002].each { |id| stub_json("/conversas/#{id}/mensagens", example["GET /conversas/#{id}/mensagens"]) }
    stub_json('/anexos/1000005/link', example['GET /anexos/1000005/link'])
    stub_request(:get, %r{\A#{base}/arquivo/EXEMPLO}o).to_return(status: 200, body: '%PDF-1.4 teste',
                                                                 headers: { 'Content-Type' => 'application/pdf' })
  end

  it 'reads totals, conversations and messages through the cursors' do
    first_page = { 'itens' => example['GET /conversas']['itens'].take(1), 'proximo_cursor' => 'c2' }
    last_page = { 'itens' => example['GET /conversas']['itens'].drop(1), 'proximo_cursor' => nil }
    stub_json('/conversas', first_page, query: { numero: '+552100000001', limite: '50' })
    stub_json('/conversas', last_page, query: { numero: '+552100000001', limite: '50', cursor: 'c2' })
    stub_json('/totais', example['GET /totais'], query: { numero: '+552100000001' })
    stub_json('/conversas/900001/mensagens', example['GET /conversas/900001/mensagens'])

    ids = []
    api.each_conversation { |item| ids << item['id'] }

    expect(ids).to eq([900_001, 900_002])
    expect(api.totals['mensagens']).to eq(8)
    expect(api.messages(900_001).size).to eq(6)
  end

  it 'waits what Retry-After asks on 429' do
    stub_request(:get, "#{base}/totais").with(query: hash_including({}))
                                        .to_return({ status: 429, headers: { 'Retry-After' => '7' } },
                                                   { status: 200, body: { mensagens: 1 }.to_json, headers: headers })

    expect(api.totals).to eq('mensagens' => 1)
    expect(waits).to eq([7])
  end

  it 'sends its own User-Agent on every call, the signed download included, and no token in the download' do
    stub_request(:get, "#{base}/totais").with(query: hash_including({}), headers: { 'User-Agent' => agent })
                                        .to_return(status: 200, body: { mensagens: 1 }.to_json, headers: headers)
    stub_request(:get, "#{base}/anexos/1000005/link").with(headers: { 'User-Agent' => agent })
                                                     .to_return(status: 200, body: example['GET /anexos/1000005/link'].to_json, headers: headers)
    download = stub_request(:get, %r{\A#{base}/arquivo/EXEMPLO}o).with(headers: { 'User-Agent' => agent }).to_return(pdf)

    api.totals
    api.open_attachment({ external_id: '1000005' }) { nil }

    expect(described_class::USER_AGENT).to eq(agent)
    expect(download).to have_been_made.once
    expect(a_request(:get, %r{/arquivo/}).with { |request| request.headers.key?('Authorization') }).not_to have_been_made
  end

  it 'waits what Retry-After asks on a 429 of the download' do
    stub_json('/anexos/1000005/link', example['GET /anexos/1000005/link'])
    stub_request(:get, %r{\A#{base}/arquivo/EXEMPLO}o).to_return({ status: 429, headers: { 'Retry-After' => '9' } }, pdf)

    body = nil
    api.open_attachment({ external_id: '1000005' }) { |io, _type, _name| body = io.read }

    expect(body).to eq('%PDF-1.4 teste')
    expect(waits).to eq([9])
  end

  it 'reads Retry-After given as an HTTP date' do
    stub_request(:get, "#{base}/totais").with(query: hash_including({}))
                                        .to_return({ status: 429, headers: { 'Retry-After' => (now[0] + 30).httpdate } },
                                                   { status: 200, body: { mensagens: 1 }.to_json, headers: headers })

    api.totals

    expect(waits).to eq([30])
  end

  it 'tries a download that answers 502 again and gives up on that attachment only when it repeats' do
    stub_json('/anexos/1000005/link', example['GET /anexos/1000005/link'])
    stub_request(:get, %r{\A#{base}/arquivo/EXEMPLO}o).to_return(status: 502, body: { error: 'arquivo_nao_entregue' }.to_json)

    expect { api.open_attachment({ external_id: '1000005' }) { nil } }
      .to raise_error(SafeFetch::HttpError) { |error| expect(error.status).to eq(502) }
    expect(a_request(:get, %r{/arquivo/EXEMPLO})).to have_been_made.times(described_class::DOWNLOAD_ATTEMPTS)
    expect(waits).to eq([2, 4])
  end

  it 'downloads a file after a single 502' do
    stub_json('/anexos/1000005/link', example['GET /anexos/1000005/link'])
    stub_request(:get, %r{\A#{base}/arquivo/EXEMPLO}o).to_return({ status: 502 }, pdf)

    body = nil
    api.open_attachment({ external_id: '1000005' }) { |io, _type, _name| body = io.read }

    expect(body).to eq('%PDF-1.4 teste')
  end

  it 'keeps under 60 calls a minute' do
    stub_json('/totais', { mensagens: 1 })

    61.times { api.send(:get_json, '/totais') }

    expect(waits.size).to eq(1)
    expect(waits.first).to be_within(0.01).of(60)
  end

  it 'slows every process of the key to 60 a minute on a 5xx of the API, and not on a 502 of a download' do
    stub_json('/anexos/1000005/link', example['GET /anexos/1000005/link'])
    stub_request(:get, %r{\A#{base}/arquivo/EXEMPLO}o).to_return(status: 502)
    expect { api.open_attachment({ external_id: '1000005' }) { nil } }.to raise_error(SafeFetch::HttpError)
    expect(pace.degraded).to be_nil

    pace.update!(per_minute: 240)
    stub_request(:get, "#{base}/totais").with(query: hash_including({}))
                                        .to_return({ status: 503 }, { status: 200, body: { mensagens: 1 }.to_json, headers: headers })
    api.totals

    expect(pace.degraded).to include('HTTP 503')
    expect(pace.limits[:per_minute]).to eq(60)
  end

  it 'stops the second number when the API answers 5xx' do
    stopping = InboxHistoryImport::Pace.new(name: pace.name, clock: -> { now[0] }, sleeper: sleeper, stop_when_degraded: true)
    second = described_class.new(base_url: base, token: 'token-teste', phone_number: '+552100000001', sleeper: sleeper, pace: stopping)
    stub_request(:get, "#{base}/totais").with(query: hash_including({})).to_return(status: 502)

    expect { second.totals }.to raise_error(InboxHistoryImport::SourceSlow, /HTTP 502/)
    expect(a_request(:get, "#{base}/totais").with(query: hash_including({}))).to have_been_made.once
  end

  it 'asks a new link when the signed one has expired' do
    stub_json('/anexos/1000005/link', example['GET /anexos/1000005/link'])
    stub_request(:get, %r{\A#{base}/arquivo/EXEMPLO}o)
      .to_return({ status: 403 }, { status: 200, body: '%PDF-1.4 teste', headers: { 'Content-Type' => 'application/pdf' } })

    body = nil
    api.open_attachment({ external_id: '1000005', filename: 'exemplo.pdf' }) { |io, _type, _name| body = io.read }

    expect(body).to eq('%PDF-1.4 teste')
    expect(a_request(:get, "#{base}/anexos/1000005/link")).to have_been_made.twice
  end

  it 'reports a file the source no longer has' do
    body = example.values.last.except('_http') # _http is a note of the example, not part of the answer
    stub_request(:get, "#{base}/anexos/1000010/link").to_return(status: 404, body: body.to_json, headers: headers)

    expect { api.open_attachment({ external_id: '1000010' }) { nil } }.to raise_error(InboxHistoryImport::AttachmentUnavailable)
  end

  it 'asks a new link when the download answers 401 and refuses an id of another number' do
    stub_json('/anexos/1000005/link', example['GET /anexos/1000005/link'])
    stub_request(:get, %r{\A#{base}/arquivo/EXEMPLO}o)
      .to_return({ status: 401 }, { status: 200, body: '%PDF-1.4 teste', headers: { 'Content-Type' => 'application/pdf' } })
    stub_request(:get, "#{base}/anexos/999/link").to_return(status: 404, body: { error: 'nao_encontrado' }.to_json, headers: headers)

    body = nil
    api.open_attachment({ external_id: '1000005' }) { |io, _type, _name| body = io.read }

    expect(body).to eq('%PDF-1.4 teste')
    expect { api.open_attachment({ external_id: '999' }) { nil } }.to raise_error(InboxHistoryImport::SourceRefused, /HTTP 404/)
  end

  # A number that leaves the list of the source answers 400 on totais/conversas and 404 on everything
  # else, signed links included: stop, do not retry, do not mark anything unavailable.
  it 'stops on a 400 of the totals and of the conversations without retrying' do
    stub_request(:get, "#{base}/totais").with(query: hash_including({})).to_return(status: 400, body: { error: 'numero_invalido' }.to_json)
    stub_request(:get, "#{base}/conversas").with(query: hash_including({})).to_return(status: 400, body: '{}')

    expect { api.totals }.to raise_error(InboxHistoryImport::SourceRefused, /HTTP 400/)
    expect { api.each_conversation { nil } }.to raise_error(InboxHistoryImport::SourceRefused)
    expect(a_request(:get, "#{base}/totais").with(query: hash_including({}))).to have_been_made.once
    expect(waits).to be_empty
  end

  it 'stops on a 404 of the messages' do
    stub_request(:get, "#{base}/conversas/900001/mensagens").with(query: hash_including({}))
                                                            .to_return(status: 404, body: { error: 'nao_encontrado' }.to_json)

    expect { api.messages('900001') }.to raise_error(InboxHistoryImport::SourceRefused)
  end

  it 'stops on a 400 or 404 of the download, also after a new link' do
    stub_json('/anexos/1000005/link', example['GET /anexos/1000005/link'])
    stub_request(:get, %r{\A#{base}/arquivo/EXEMPLO}o).to_return({ status: 404 }, { status: 403 }, { status: 400 })

    expect { api.open_attachment({ external_id: '1000005' }) { nil } }.to raise_error(InboxHistoryImport::SourceRefused, /HTTP 404/)
    expect { api.open_attachment({ external_id: '1000005' }) { nil } }.to raise_error(InboxHistoryImport::SourceRefused, /HTTP 400/)
  end

  it 'waits up to 90 seconds for an answer of the API' do
    stub_json('/totais', example['GET /totais'], query: { numero: '+552100000001' })
    allow(SafeFetch).to receive(:fetch).and_call_original

    api.totals

    expect(SafeFetch).to have_received(:fetch).with(anything, hash_including(read_timeout: 90))
  end

  it 'imports the example of the contract into a WhatsApp inbox' do
    stub_example
    account = create(:account)
    create(:user, account: account, email: 'atendente@example.com', name: 'Atendente Exemplo')
    channel = create(:channel_whatsapp, account: account, phone_number: '+552100000001', provider: 'whatsapp_cloud',
                                        sync_templates: false, validate_provider_config: false)

    importer = InboxHistoryImport::Importer.new(account: account, inbox: channel.inbox, source: api, batch: 'exemplo-1')
    stats = importer.perform

    expect(stats).to include(conversations_created: 2, messages_created: 8, notes_created: 1, activities_created: 1,
                             attachments_imported: 1, attachments_unavailable: 1, conversations_failed: 0)
    check = importer.reconciliation(api.totals)
    expect(check['origem_x_lido'].values).to all(satisfy { |item| item['origem'] == item['lido'] })
    expect(check['lido_x_tratado']['confere']).to be(true)
    stored = channel.inbox.messages.find_by!(source_id: 'wamid.FICTICIO5').attachments.first
    expect(stored.file_type).to eq('file')
    expect(stored.file.download).to eq('%PDF-1.4 teste')
  end

  it 'counts a file that keeps answering 502 as a failed attachment and imports the rest' do
    stub_example
    stub_request(:get, %r{\A#{base}/arquivo/EXEMPLO}o).to_return(status: 502, body: { error: 'arquivo_nao_entregue' }.to_json)
    account = create(:account)
    channel = create(:channel_whatsapp, account: account, phone_number: '+552100000001', provider: 'whatsapp_cloud',
                                        sync_templates: false, validate_provider_config: false)

    stats = InboxHistoryImport::Importer.new(account: account, inbox: channel.inbox, source: api, batch: 'exemplo-502').perform

    expect(stats).to include(conversations_created: 2, messages_created: 8, attachments_imported: 0, attachments_failed: 1,
                             attachments_unavailable: 1, conversations_failed: 0)
    expect(channel.inbox.messages.find_by!(source_id: 'wamid.FICTICIO5').attachments).to be_empty
  end

  it 'stops the whole run when the download of a file is refused, instead of counting it as failed' do
    stub_example
    stub_request(:get, %r{\A#{base}/arquivo/EXEMPLO}o).to_return(status: 404, body: { error: 'nao_encontrado' }.to_json)
    account = create(:account)
    channel = create(:channel_whatsapp, account: account, phone_number: '+552100000001', provider: 'whatsapp_cloud',
                                        sync_templates: false, validate_provider_config: false)
    importer = InboxHistoryImport::Importer.new(account: account, inbox: channel.inbox, source: api, batch: 'exemplo-404')

    expect { importer.perform }.to raise_error(InboxHistoryImport::SourceRefused)
    expect(importer.stats).to include(attachments_imported: 0, attachments_failed: 0)
  end

  it 'lists the unread conversations of the number through the cursors, ids and counts only' do
    first_page = { 'itens' => [{ 'conversa_id' => 900_001, 'nao_lidas' => 2, 'primeira_nao_lida_id' => 'm9' }], 'proximo_cursor' => 'n2' }
    last_page = { 'itens' => [{ 'conversa_id' => 900_002, 'nao_lidas' => 1, 'primeira_nao_lida_id' => nil }], 'proximo_cursor' => nil }
    stub_json('/nao_lidas', first_page, query: { numero: '+552100000001', limite: '200' })
    stub_json('/nao_lidas', last_page, query: { numero: '+552100000001', limite: '200', cursor: 'n2' })

    items = []
    api.each_unread { |item| items << item }

    expect(items.pluck('conversa_id', 'nao_lidas')).to eq([[900_001, 2], [900_002, 1]])
  end
end

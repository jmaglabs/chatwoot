require 'rails_helper'
require 'aws-sdk-s3'

RSpec.describe DatabaseBackups::RestoreCheck do
  let(:now) { Time.utc(2027, 2, 1, 7, 30) }
  let(:client) { Aws::S3::Client.new(stub_responses: true) }
  let(:dump_bytes) { "PGDMP fake dump #{'y' * 50}" }
  let(:service) { described_class.new(client: client, now: now) }
  let(:live_tables) { ActiveRecord::Base.connection.tables.size }

  def key_for(time)
    "db-backups/#{time.strftime('%Y/%m/%d')}/chatwoot-db-#{time.strftime('%Y%m%dT%H%M%SZ')}-abc123def456.dump"
  end

  around do |example|
    with_modified_env('STORAGE_BUCKET_NAME' => 'attachments', 'STORAGE_ACCESS_KEY_ID' => 'id',
                      'STORAGE_SECRET_ACCESS_KEY' => 'secret', 'DB_BACKUP_PREFIX' => nil) { example.run }
  end

  before do
    newest = now - 30.minutes
    client.stub_responses(:list_objects_v2, contents: [
                            { key: key_for(now - 2.days), size: 10 },
                            { key: key_for(newest), size: dump_bytes.bytesize },
                            { key: 'db-backups/README.txt', size: 1 }
                          ])
    client.stub_responses(:get_object, body: dump_bytes)
    allow(DatabaseBackups::PgTools).to receive(:verify).and_return(live_tables)
  end

  it 'downloads the newest copy and reads it whole' do
    result = service.perform

    expect(result.key).to eq(key_for(now - 30.minutes))
    expect(result.tables).to eq(live_tables)
    expect(result.live_tables).to eq(live_tables)
    get = client.api_requests.find { |request| request[:operation_name] == :get_object }
    expect(get[:params][:key]).to eq(key_for(now - 30.minutes))
    expect(DatabaseBackups::PgTools).to have_received(:verify).once
  end

  it 'never writes to a database' do
    expect { service.perform }.not_to(change { ActiveRecord::Base.connection.tables.size })
  end

  it 'fails when the copy misses tables' do
    allow(DatabaseBackups::PgTools).to receive(:verify).and_return(live_tables - 10)

    expect { service.perform }.to raise_error(described_class::Error, /tabelas/)
  end

  it 'fails when the newest copy is too old' do
    client.stub_responses(:list_objects_v2, contents: [{ key: key_for(now - 3.days), size: dump_bytes.bytesize }])

    expect { service.perform }.to raise_error(described_class::Error, /parou/)
  end

  it 'fails when there is no copy' do
    client.stub_responses(:list_objects_v2, contents: [])

    expect { service.perform }.to raise_error(described_class::Error, /Nenhuma/)
  end

  it 'fails when the download is incomplete' do
    client.stub_responses(:get_object, body: 'short')

    expect { service.perform }.to raise_error(described_class::Error, /Baixei/)
  end
end

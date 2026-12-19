require 'rails_helper'
require 'aws-sdk-s3'

RSpec.describe DatabaseBackups::OffsiteBackup do
  let(:now) { Time.utc(2027, 1, 20, 7, 0, 5) }
  let(:client) { Aws::S3::Client.new(stub_responses: true) }
  let(:settings) { DatabaseBackups::Settings.new }
  let(:dump_bytes) { "PGDMP fake dump #{'x' * 100}" }
  let(:service) { described_class.new(settings: settings, client: client, now: now, retry_wait: 0) }
  let(:env) do
    { 'STORAGE_BUCKET_NAME' => 'attachments', 'STORAGE_ACCESS_KEY_ID' => 'id', 'STORAGE_SECRET_ACCESS_KEY' => 'secret',
      'DB_BACKUP_ENABLED' => nil, 'DB_BACKUP_PREFIX' => nil, 'DB_BACKUP_RETENTION_DAYS' => nil }
  end

  def key_for(time, sha = 'abc123def456')
    "db-backups/#{time.strftime('%Y/%m/%d')}/chatwoot-db-#{time.strftime('%Y%m%dT%H%M%SZ')}-#{sha}.dump"
  end

  def version(time, version_id = "v-#{time.to_i}", key: key_for(time))
    { key: key, version_id: version_id, last_modified: time }
  end

  around { |example| with_modified_env(env) { example.run } }

  before do
    stub_const('GIT_HASH', 'abc123def4567890')
    allow(DatabaseBackups::PgTools).to receive(:dump) { |path| File.binwrite(path, dump_bytes) }
    allow(DatabaseBackups::PgTools).to receive(:verify).and_return(42)
    client.stub_responses(:head_object, content_length: dump_bytes.bytesize)
    client.stub_responses(:list_object_versions, versions: [], delete_markers: [])
  end

  describe '#perform' do
    it 'dumps, checks and sends the copy to its dated folder with its MD5' do
      result = service.perform

      expect(result.key).to eq('db-backups/2027/01/20/chatwoot-db-20270120T070005Z-abc123def456.dump')
      expect(result.bytes).to eq(dump_bytes.bytesize)
      expect(result.tables).to eq(42)
      put = client.api_requests.find { |request| request[:operation_name] == :put_object }
      expect(put[:params]).to include(bucket: 'attachments', key: result.key,
                                      content_md5: Digest::MD5.base64digest(dump_bytes))
      expect(put[:params][:metadata]).to include('tables' => '42', 'sha256' => Digest::SHA256.hexdigest(dump_bytes))
    end

    it 'uses the separate bucket and folder when DB_BACKUP_* is set' do
      with_modified_env('DB_BACKUP_BUCKET_NAME' => 'backups-only', 'DB_BACKUP_PREFIX' => 'chatwoot-db') do
        result = service.perform

        expect(result.key).to start_with('chatwoot-db/2027/01/20/')
        put = client.api_requests.find { |request| request[:operation_name] == :put_object }
        expect(put[:params][:bucket]).to eq('backups-only')
      end
    end

    it 'leaves no file behind' do
      paths = []
      allow(DatabaseBackups::PgTools).to receive(:dump) do |path|
        paths << path
        File.binwrite(path, dump_bytes)
      end

      service.perform

      expect(paths.size).to eq(1)
      expect(File.exist?(paths.first)).to be(false)
    end

    it 'fails and deletes nothing when the dump fails' do
      allow(DatabaseBackups::PgTools).to receive(:dump).and_raise(DatabaseBackups::PgTools::Error, 'pg_dump falhou')

      expect { service.perform }.to raise_error(DatabaseBackups::PgTools::Error)
      expect(client.api_requests.map { |request| request[:operation_name] }).not_to include(:put_object, :delete_object)
    end

    it 'fails when the bucket kept a different size, before deleting old copies' do
      client.stub_responses(:head_object, content_length: 3)

      expect { service.perform }.to raise_error(described_class::Error, /3 bytes/)
      expect(client.api_requests.map { |request| request[:operation_name] }).not_to include(:delete_object)
    end

    it 'tries the upload again and gives up after three attempts' do
      client.stub_responses(:put_object, 'AccessDenied', 'AccessDenied', {})

      service.perform

      expect(client.api_requests.count { |request| request[:operation_name] == :put_object }).to eq(3)
    end

    it 'raises after three failed uploads' do
      client.stub_responses(:put_object, 'AccessDenied')

      expect { service.perform }.to raise_error(described_class::Error, /Envio ao bucket falhou/)
    end

    it 'keeps the copy and reports apart when only the cleanup fails' do
      old = now - 40.days
      client.stub_responses(:list_object_versions, versions: [version(old)], delete_markers: [])
      client.stub_responses(:delete_object, 'AccessDenied')
      allow(service).to receive(:newest_keys).and_return([])

      result = service.perform

      expect(result.key).to start_with('db-backups/2027/01/20/')
      expect(result.pruned).to be_nil
      expect(result.prune_error).to include('AccessDenied')
    end

    it 'refuses to run without bucket or key' do
      with_modified_env('STORAGE_BUCKET_NAME' => nil) do
        expect { service.perform }.to raise_error(described_class::Error)
      end
      expect(DatabaseBackups::PgTools).not_to have_received(:dump)
    end
  end

  describe '#prune' do
    def deleted
      client.api_requests.select { |request| request[:operation_name] == :delete_object }.map { |request| request[:params] }
    end

    it 'deletes every version of copies older than 30 days and keeps the rest' do
      old = now - 31.days
      recent = (0..9).map { |days| now - days.days }
      client.stub_responses(:list_object_versions,
                            versions: [version(old, 'v1'), version(old, 'v2')] + recent.map { |time| version(time) },
                            delete_markers: [version(old, 'marker')])

      expect(service.prune).to eq(3)
      expect(deleted).to contain_exactly({ bucket: 'attachments', key: key_for(old), version_id: 'v1' },
                                         { bucket: 'attachments', key: key_for(old), version_id: 'v2' },
                                         { bucket: 'attachments', key: key_for(old), version_id: 'marker' })
    end

    it 'never touches files that are not daily copies of the folder' do
      old = now - 90.days
      foreign = [
        version(old, 'a', key: 'db-backups/notes.txt'),
        version(old, 'b', key: "db-backups-old/#{key_for(old).delete_prefix('db-backups/')}"),
        version(old, 'c', key: 'db-backups/2026/10/21/chatwoot-db-20261020T070000Z.dump'),
        version(old, 'd', key: 'abcdef123456attachment')
      ]
      client.stub_responses(:list_object_versions,
                            versions: foreign + (0..9).map { |days| version(now - days.days) }, delete_markers: [])

      expect(service.prune).to eq(0)
      expect(deleted).to be_empty
    end

    it 'keeps the 7 newest copies even when all are old' do
      times = (40..49).map { |days| now - days.days }
      client.stub_responses(:list_object_versions, versions: times.map { |time| version(time) }, delete_markers: [])

      expect(service.prune).to eq(3)
      expect(deleted.pluck(:key)).to match_array(times.last(3).map { |time| key_for(time) })
    end

    it 'respects a longer retention' do
      with_modified_env('DB_BACKUP_RETENTION_DAYS' => '60') do
        times = [now - 45.days] + (0..9).map { |days| now - days.days }
        client.stub_responses(:list_object_versions, versions: times.map { |time| version(time) }, delete_markers: [])

        expect(service.prune).to eq(0)
      end
    end

    it 'hides old copies when the bucket does not list versions' do
      old = now - 31.days
      client.stub_responses(:list_object_versions, 'NotImplemented')
      client.stub_responses(:list_objects_v2,
                            contents: ([old] + (0..9).map { |days| now - days.days }).map { |time| { key: key_for(time), last_modified: time } })

      expect(service.prune).to eq(1)
      expect(deleted).to eq([{ bucket: 'attachments', key: key_for(old) }])
    end
  end

  describe '.stamp_of' do
    it 'reads the time of a copy only inside its folder and with a matching date' do
      expect(described_class.stamp_of(key_for(now), 'db-backups')).to eq(Time.utc(2027, 1, 20, 7, 0, 5))
      expect(described_class.stamp_of(key_for(now), 'other')).to be_nil
      expect(described_class.stamp_of('db-backups/2027/01/21/chatwoot-db-20270120T070005Z.dump', 'db-backups')).to be_nil
      expect(described_class.stamp_of('db-backups/2027/13/20/chatwoot-db-20271320T070005Z.dump', 'db-backups')).to be_nil
    end
  end
end

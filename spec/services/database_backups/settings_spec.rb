require 'rails_helper'

RSpec.describe DatabaseBackups::Settings do
  subject(:settings) { described_class.new }

  let(:storage) do
    { 'STORAGE_BUCKET_NAME' => 'attachments', 'STORAGE_ACCESS_KEY_ID' => 'id', 'STORAGE_SECRET_ACCESS_KEY' => 'secret',
      'STORAGE_REGION' => 'us-east-005', 'STORAGE_ENDPOINT' => 'https://s3.example.test', 'STORAGE_FORCE_PATH_STYLE' => 'true',
      'DB_BACKUP_ENABLED' => nil, 'DB_BACKUP_PREFIX' => nil, 'DB_BACKUP_RETENTION_DAYS' => nil, 'DB_BACKUP_BUCKET_NAME' => nil }
  end

  around { |example| with_modified_env(storage) { example.run } }

  it 'reuses the attachments bucket in the db-backups folder for 30 days' do
    expect(settings).to be_enabled
    expect(settings.bucket).to eq('attachments')
    expect(settings.region).to eq('us-east-005')
    expect(settings.force_path_style).to be(true)
    expect(settings.prefix).to eq('db-backups')
    expect(settings.retention_days).to eq(30)
  end

  it 'prefers DB_BACKUP_* values' do
    with_modified_env('DB_BACKUP_BUCKET_NAME' => 'backups-only', 'DB_BACKUP_RETENTION_DAYS' => '45') do
      expect(settings.bucket).to eq('backups-only')
      expect(settings.retention_days).to eq(45)
    end
  end

  it 'never keeps less than 7 days' do
    with_modified_env('DB_BACKUP_RETENTION_DAYS' => '1') { expect(settings.retention_days).to eq(7) }
  end

  it 'accepts only a plain folder name' do
    ['', '/', '../x', 'a/b', '*', 'Backups'].each do |prefix|
      with_modified_env('DB_BACKUP_PREFIX' => prefix) { expect(settings.prefix).to eq('db-backups') }
    end
    with_modified_env('DB_BACKUP_PREFIX' => 'chatwoot-db') { expect(settings.prefix).to eq('chatwoot-db') }
  end

  it 'is off without a bucket or when turned off' do
    with_modified_env('STORAGE_BUCKET_NAME' => nil) { expect(settings).not_to be_enabled }
    with_modified_env('DB_BACKUP_ENABLED' => 'false') { expect(settings).not_to be_enabled }
  end

  it 'builds an S3 client for the endpoint' do
    client = settings.s3_client

    expect(client.config.endpoint.to_s).to eq('https://s3.example.test')
    expect(client.config.force_path_style).to be(true)
  end
end

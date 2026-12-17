# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('db/migrate/20261219100000_add_custom_secret_to_webhooks')

RSpec.describe AddCustomSecretToWebhooks do
  let(:account) { create(:account) }

  def migrate(direction)
    ActiveRecord::Migration.suppress_messages { described_class.migrate(direction) }
    Webhook.reset_column_information
  end

  after { Webhook.reset_column_information }

  it 'marks the old OpenBot webhooks as signed and keeps the others on the Chatwoot secret' do
    migrate(:down)
    connection = ActiveRecord::Base.connection
    insert = lambda do |url, format|
      connection.select_value(<<~SQL.squish)
        INSERT INTO webhooks (account_id, url, secret, payload_format, subscriptions, webhook_type, created_at, updated_at)
        VALUES (#{account.id}, #{connection.quote(url)}, 'stored-secret-0123456789', #{format},
                '["message_created"]', 0, NOW(), NOW()) RETURNING id
      SQL
    end
    openbot_id = insert.call('https://signal.example.com/v1/webhooks/abc', 1)
    chatwoot_id = insert.call('https://receiver.example.com/hooks', 0)

    migrate(:up)

    expect(Webhook.find(openbot_id)).to have_attributes(custom_secret: true, payload_format: 'openbot',
                                                        secret: 'stored-secret-0123456789')
    expect(Webhook.find(openbot_id)).to be_signed_by_user
    expect(Webhook.find(chatwoot_id)).to have_attributes(custom_secret: false, secret: 'stored-secret-0123456789')
  end
end

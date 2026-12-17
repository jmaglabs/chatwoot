# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('db/migrate/20261219100100_drop_signing_secret_from_webhook_audits')

RSpec.describe DropSigningSecretFromWebhookAudits do
  it 'removes the pasted secrets already recorded in the webhook audits and leaves the rest' do
    account = create(:account)
    webhook = create(:webhook, account: account)
    leaked = Audited::Audit.create!(auditable: webhook, associated: account, action: 'update',
                                    audited_changes: { 'name' => %w[A B], 'signing_secret' => [nil, 'leaked-secret-0123456789'],
                                                       'remove_signing_secret' => [nil, false] })
    other = Audited::Audit.create!(auditable: account, action: 'update',
                                   audited_changes: { 'signing_secret' => 'not-a-webhook' })

    ActiveRecord::Migration.suppress_messages { described_class.migrate(:up) }

    expect(leaked.reload.audited_changes).to eq('name' => %w[A B])
    expect(other.reload.audited_changes).to eq('signing_secret' => 'not-a-webhook')
  end
end

require 'rails_helper'

RSpec.describe Webhook do
  describe 'validations' do
    it { is_expected.to validate_presence_of(:account_id) }
  end

  describe 'inbox ownership' do
    let(:account) { create(:account) }

    it 'rejects a nonexistent inbox ID' do
      missing_inbox_id = create(:inbox, account: account).id + 1
      record = build(:webhook, account: account, inbox_id: missing_inbox_id)

      expect(record).not_to be_valid
      expect(record.errors[:inbox_id]).to include('must belong to the same account as the webhook')
    end

    it 'allows an inbox belonging to the same account' do
      inbox = create(:inbox, account: account)
      record = build(:webhook, account: account, inbox: inbox)

      expect(record).to be_valid
    end

    it 'rejects an inbox belonging to another account' do
      record = build(:webhook, account: account, inbox: create(:inbox))

      expect(record).not_to be_valid
      expect(record.errors[:inbox_id]).to include('must belong to the same account as the webhook')
    end

    it 'allows account-wide webhooks without an inbox' do
      expect(build(:webhook, account: account, inbox: nil)).to be_valid
    end

    it 'rejects reassignment to a foreign inbox on update' do
      record = create(:webhook, account: account, inbox: create(:inbox, account: account))
      original_inbox_id = record.inbox_id

      expect(record.update(inbox: create(:inbox))).to be false
      expect(record.reload.inbox_id).to eq(original_inbox_id)
    end
  end

  describe 'associations' do
    it { is_expected.to belong_to(:account) }
  end

  describe 'secret token' do
    let!(:account) { create(:account) }

    it 'auto-generates a secret on create' do
      webhook = create(:webhook, account: account)
      expect(webhook.secret).to be_present
    end

    it 'does not regenerate the secret on update' do
      webhook = create(:webhook, account: account)
      original_secret = webhook.secret
      webhook.update!(url: "#{webhook.url}?updated=1")
      expect(webhook.reload.secret).to eq(original_secret)
    end
  end

  describe 'OpenBot payload format' do
    let!(:account) { create(:account) }
    let(:openbot_secret) { 'openbot-signing-secret-0123456789' }

    it 'uses the Chatwoot format by default' do
      expect(create(:webhook, account: account)).to be_format_chatwoot
    end

    it 'stores the pasted signing secret instead of generating one' do
      webhook = create(:webhook, account: account, payload_format: :openbot, signing_secret: "  #{openbot_secret}  ")

      expect(webhook.reload.secret).to eq(openbot_secret)
      expect(webhook).to be_format_openbot
    end

    it 'requires the signing secret when created with the OpenBot format' do
      webhook = build(:webhook, account: account, payload_format: :openbot)

      expect(webhook).not_to be_valid
      expect(webhook.errors[:base]).to include(I18n.t('errors.webhook.signing_secret_required'))
    end

    it 'requires the signing secret when an existing webhook switches to the OpenBot format' do
      webhook = create(:webhook, account: account)

      expect(webhook.update(payload_format: :openbot)).to be false
      expect(webhook.reload).to be_format_chatwoot
    end

    it 'keeps the stored secret when other fields change' do
      webhook = create(:webhook, account: account, payload_format: :openbot, signing_secret: openbot_secret)

      webhook.update!(name: 'Nova', signing_secret: '')

      expect(webhook.reload.secret).to eq(openbot_secret)
    end

    it 'rejects a signing secret that is too short' do
      webhook = build(:webhook, account: account, payload_format: :openbot, signing_secret: 'short')

      expect(webhook).not_to be_valid
      expect(webhook.errors[:base]).to include(I18n.t('errors.webhook.signing_secret_length', min: 16, max: 512))
    end

    it 'rejects an unknown format without raising' do
      webhook = build(:webhook, account: account, payload_format: 'unknown')

      expect(webhook).not_to be_valid
      expect(webhook.errors[:payload_format]).to be_present
    end

    it 'issues a new Chatwoot secret when switching back to the Chatwoot format' do
      webhook = create(:webhook, account: account, payload_format: :openbot, signing_secret: openbot_secret)

      webhook.update!(payload_format: :chatwoot)

      expect(webhook.reload.secret).to be_present
      expect(webhook.secret).not_to eq(openbot_secret)
    end
  end
end

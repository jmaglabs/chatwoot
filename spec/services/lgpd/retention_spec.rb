require 'rails_helper'

# Dados fictícios.
RSpec.describe Lgpd::Retention do
  let(:account) { create(:account, locale: 'pt_BR') }

  def old_contact(name, **attributes)
    create(:contact, account: account, name: name, **attributes).tap do |contact|
      contact.update_columns(created_at: 3.years.ago, last_activity_at: 3.years.ago) # rubocop:disable Rails/SkipsModelValidations
    end
  end

  def conversation(contact, status:, last_activity_at: 3.years.ago)
    create(:conversation, account: account, contact: contact).tap do |item|
      item.update_columns(status: Conversation.statuses[status], last_activity_at: last_activity_at) # rubocop:disable Rails/SkipsModelValidations
    end
  end

  it 'is off with 24 months by default' do
    expect(described_class.settings(account)).to eq(enabled: false, months: 24)
  end

  it 'counts only old contacts without open or recent conversations, not yet anonymized', :aggregate_failures do
    eligible = old_contact('Antigo Fictício')
    conversation(eligible, status: :resolved)
    conversation(old_contact('Aberto Fictício'), status: :open)
    conversation(old_contact('Recente Fictício'), status: :resolved, last_activity_at: 1.month.ago)
    done = old_contact('Feito Fictício')
    LgpdAnonymization.create!(account: account, contact_id: done.id, source: 'retention', status: 'done')
    create(:contact, account: account, name: 'Novo Fictício')
    create(:contact, name: 'Outra Conta').update_columns(last_activity_at: 3.years.ago) # rubocop:disable Rails/SkipsModelValidations

    expect(described_class.new(account).eligible.pluck(:id)).to eq([eligible.id])
    expect(described_class.new(account, months: 120).count).to eq(0)
  end

  it 'anonymizes the eligible contacts and shows the run in the background list', :aggregate_failures do
    contact = old_contact('Antigo Fictício')

    described_class.new(account).run!

    expect(contact.reload.name).to eq("Contato anonimizado ##{contact.id}")
    expect(LgpdAnonymization.find_by(contact_id: contact.id)).to have_attributes(source: 'retention', status: 'done')
    run = CrmAiBackgroundRun.find_by(account: account, kind: 'lgpd_retention')
    expect(run).to have_attributes(items_processed: 1)
    expect(Audited::Audit.where(auditable_type: 'Contact', auditable_id: contact.id, action: 'anonymize').count).to eq(1)
  end
end

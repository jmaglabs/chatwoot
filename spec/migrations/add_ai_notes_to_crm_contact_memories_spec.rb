# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('db/migrate/20270320100000_add_ai_notes_to_crm_contact_memories')

RSpec.describe AddAiNotesToCrmContactMemories do
  let(:account) { create(:account) }
  let(:source) { create(:crm_lead_source, account: account) }

  def lead(*form_dates, **attributes)
    contact = create(:contact, :with_email, :with_phone_number, account: account, **attributes)
    form_dates.each { |date| create(:crm_lead_source_event, lead_source: source, contact_id: contact.id, created_at: date) }
    contact
  end

  it 'marks the contacts a form gave an email and a phone to', :aggregate_failures do
    first = 3.days.ago.change(usec: 0)
    one_form = lead(first)
    two_forms = lead(first, 1.day.ago)
    only_email = lead(first, phone_number: nil)
    no_form = lead

    ActiveRecord::Migration.suppress_messages { described_class.new.send(:mark_leads_from_forms) }

    expect(one_form.reload.typed_link_at).to eq(first)
    expect(two_forms.reload.typed_link_at).to eq(Crm::Ai::PersonProof::ALWAYS)
    expect([only_email, no_form].map { |contact| contact.reload.typed_link_at }).to all(be_nil)
  end
end

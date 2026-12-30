require 'rails_helper'

describe ContactMergeAction do
  subject(:contact_merge) { described_class.new(account: account, base_contact: base_contact, mergee_contact: mergee_contact).perform }

  let!(:account) { create(:account) }
  let!(:base_contact) do
    create(:contact, identifier: 'base_contact', email: 'old@old.com', phone_number: '', custom_attributes: { val_test: 'old', val_empty_old: '' },
                     account: account)
  end
  let!(:mergee_contact) do
    create(:contact, identifier: '', email: 'new@new.com', phone_number: '+12212345',
                     custom_attributes: { val_test: 'new', val_new: 'new', val_empty_new: '' }, account: account)
  end

  before do
    2.times.each do
      create(:conversation, contact: base_contact)
      create(:conversation, contact: mergee_contact)
      create(:message, sender: mergee_contact)
      create(:note, contact: mergee_contact, account: mergee_contact.account)
    end
  end

  describe '#perform' do
    it 'deletes mergee_contact' do
      contact_merge
      expect { mergee_contact.reload }.to raise_error(ActiveRecord::RecordNotFound)
    end

    it 'copies information from mergee contact to base contact' do
      contact_merge
      base_contact.reload
      expect(base_contact.identifier).to eq('base_contact')
      expect(base_contact.email).to eq('old@old.com')
      expect(base_contact.phone_number).to eq('+12212345')
      expect(base_contact.custom_attributes['val_test']).to eq('old')
      expect(base_contact.custom_attributes['val_new']).to eq('new')
      expect(base_contact.custom_attributes['val_empty_old']).to eq('')
      expect(base_contact.custom_attributes['val_empty_new']).to eq('')
    end

    context 'when base contact and merge contact are same' do
      it 'does not delete contact' do
        mergee_contact = base_contact
        contact_merge
        expect(mergee_contact.reload).not_to be_nil
      end
    end

    context 'when mergee contact has conversations' do
      it 'moves the conversations to base contact' do
        contact_merge
        expect(base_contact.conversations.count).to be 4
      end
    end

    context 'when mergee contact has contact inboxes' do
      it 'moves the contact inboxes to base contact' do
        contact_merge
        expect(base_contact.contact_inboxes.count).to be 4
      end
    end

    context 'when mergee contact has messages' do
      it 'moves the messages to base contact' do
        contact_merge
        expect(base_contact.messages.count).to be 2
      end
    end

    context 'when mergee contact has notes' do
      it 'moves the notes to base contact' do
        expect(base_contact.notes.count).to be 0
        expect(mergee_contact.notes.count).to be 2

        contact_merge

        expect(base_contact.reload.notes.count).to be 2
      end
    end

    context 'when the contacts have notes for the AI' do
      def notes
        CrmContactMemory.where(contact_id: base_contact.id).oldest_first.pluck(:content)
      end

      it 'keeps the notes of both, once each' do
        create(:crm_contact_memory, account: account, contact: base_contact, content: 'Prefere contato pela manhã.', created_at: 3.days.ago)
        create(:crm_contact_memory, account: account, contact: mergee_contact, content: " prefere  contato\npela MANHÃ. ")
        moved = create(:crm_contact_memory, account: account, contact: mergee_contact, content: 'Cliente desde 2020.', created_at: 2.days.ago)
        create(:crm_contact_memory, account: account, contact: mergee_contact, content: 'cliente desde 2020.', created_at: 1.day.ago)

        contact_merge

        expect(notes).to eq(['Prefere contato pela manhã.', 'cliente desde 2020.'])
        expect(CrmContactMemory.exists?(moved.id)).to be(false)
      end

      it 'stops at the limit: first the ones of the kept contact, then the newest of the other', :aggregate_failures do
        stub_const('CrmContactMemory::MAX_PER_CONTACT', 3)
        create(:crm_contact_memory, account: account, contact: base_contact, content: 'Da base', created_at: 9.days.ago)
        create(:crm_contact_memory, account: account, contact: mergee_contact, content: 'Antiga', created_at: 8.days.ago)
        create(:crm_contact_memory, account: account, contact: mergee_contact, content: 'Recente', created_at: 2.days.ago)
        create(:crm_contact_memory, account: account, contact: mergee_contact, content: 'Nova', created_at: 1.day.ago)

        contact_merge

        expect(notes).to eq(['Da base', 'Recente', 'Nova'])
        expect(CrmContactMemory.count).to eq(3)
      end

      it 'keeps the date of each note, and the one of the team between two equal ones', :aggregate_failures do
        create(:crm_contact_memory, :of_ai, account: account, contact: base_contact, content: 'prefere MANHÃ')
        create(:crm_contact_memory, account: account, contact: mergee_contact, content: 'Prefere manhã')
        old = create(:crm_contact_memory, :of_ai, account: account, contact: mergee_contact, content: 'Pediu troca', updated_at: 40.days.ago)

        contact_merge

        expect(notes).to contain_exactly('Prefere manhã', 'Pediu troca')
        expect(old.reload.updated_at).to be_within(1.minute).of(40.days.ago)
      end

      it 'brings only the ones of the team when no person said both are the same', :aggregate_failures do
        create(:crm_contact_memory, account: account, contact: mergee_contact, content: 'Da equipe')
        create(:crm_contact_memory, :of_ai, account: account, contact: mergee_contact, content: 'Da IA')

        described_class.new(account: account, base_contact: base_contact, mergee_contact: mergee_contact, joined_by: :typed_details).perform

        expect(notes).to eq(['Da equipe'])
        expect(CrmContactMemory.count).to eq(1)
        expect(base_contact.reload.typed_link_at).to eq(Crm::Ai::PersonProof::ALWAYS)
      end
    end

    context 'when one of the contacts has an email or phone nobody proved' do
      it 'keeps the oldest date', :aggregate_failures do
        base_contact.update!(typed_link_at: 1.day.ago)
        mergee_contact.update!(typed_link_at: 3.days.ago)

        contact_merge

        expect(base_contact.reload.typed_link_at).to be_within(1.minute).of(3.days.ago)
      end
    end

    context 'when the contacts have a lead mark' do
      it 'moves the mark to the base contact' do
        mark = create(:crm_lead_mark, account: account, contact: mergee_contact)

        contact_merge

        expect(CrmLeadMark.sole).to have_attributes(id: mark.id, contact_id: base_contact.id, active: true)
      end

      it 'keeps the choice of the base contact, even when it was unmarked by hand' do
        create(:crm_lead_mark, account: account, contact: mergee_contact)
        mark = create(:crm_lead_mark, account: account, contact: base_contact, active: false)

        contact_merge

        expect(CrmLeadMark.sole).to have_attributes(id: mark.id, active: false)
      end

      it 'keeps the customer, the temperature and the history of both' do
        base_mark = create(:crm_lead_mark, account: account, contact: base_contact)
        mergee_mark = create(:crm_lead_mark, account: account, contact: mergee_contact)
        mergee_mark.change_temperature!('hot')
        mergee_mark.change_status!('customer')

        contact_merge

        expect(base_mark.reload).to have_attributes(status: 'customer', status_changed_at: mergee_mark.status_changed_at, temperature: 'hot')
        expect(CrmLeadChange.where(contact_id: base_contact.id).pluck(:to_value)).to contain_exactly('hot', 'customer')
      end

      it 'fills the empty fields of the record with the other one, keeping what the base already had' do
        base_mark = create(:crm_lead_mark, account: account, contact: base_contact, interest: 'Plano mensal')
        create(:crm_lead_mark, account: account, contact: mergee_contact, interest: 'Plano anual', next_step: 'Ligar',
                               estimated_value_cents: 9900)

        contact_merge

        expect(base_mark.reload).to have_attributes(interest: 'Plano mensal', next_step: 'Ligar', estimated_value_cents: 9900)
      end
    end

    it 'moves the ad clicks and the deals to the base contact' do
      ad = CrmAd.create!(account: account, source_id: '101', first_seen_at: 1.day.ago, last_seen_at: 1.day.ago)
      click = ad.clicks.create!(account: account, contact: mergee_contact, clicked_at: 1.day.ago)
      deal = create(:crm_task, funnel: create(:crm_funnel, account: account), contact: mergee_contact)

      contact_merge

      expect([click.reload.contact_id, deal.reload.contact_id]).to eq([base_contact.id, base_contact.id])
    end

    context 'when mergee contact has a higher contact type' do
      let(:mergee_contact) { create(:contact, account: account, email: 'new@new.com', contact_type: :customer) }

      it 'keeps the higher contact type on base contact' do
        contact_merge
        expect(base_contact.reload).to be_customer
      end
    end

    context 'when contacts belong to a different account' do
      it 'throws an exception' do
        new_account = create(:account)
        expect do
          described_class.new(account: new_account, base_contact: base_contact,
                              mergee_contact: mergee_contact).perform
        end.to raise_error('contact does not belong to the account')
      end
    end
  end
end

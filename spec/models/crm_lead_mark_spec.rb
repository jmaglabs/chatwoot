require 'rails_helper'

RSpec.describe CrmLeadMark do
  let(:account) { create(:account) }
  let(:contact) { create(:contact, account: account) }
  let(:user) { create(:user, account: account) }
  let(:rule) { create(:crm_lead_rule, account: account, name: 'Anúncios') }

  describe '.mark_by_rule!' do
    it 'marks the contact once, with the rule as origin' do
      mark = described_class.mark_by_rule!(contact, rule)

      expect(mark).to have_attributes(active: true, origin: 'rule', rule_id: rule.id, origin_label: 'Anúncios', account_id: account.id)
      expect(described_class.mark_by_rule!(contact, rule)).to be_nil
    end

    it 'adds the title of the ad to the origin, within the column size' do
      mark = described_class.mark_by_rule!(contact, rule, ad_headline: "  Promoção   de\nteste ")
      expect(mark.origin_label).to eq('Anúncios · Promoção de teste')

      other = described_class.mark_by_rule!(create(:contact, account: account), rule, ad_headline: 'x' * 200)
      expect(other.origin_name.length).to eq(120)
    end

    it 'uses the lead source as origin, and keeps its name after it is deleted' do
      source = create(:crm_lead_source, account: account, name: 'Site')
      rule = create(:crm_lead_rule, account: account, condition_type: 'lead_source', lead_source: source)
      mark = described_class.mark_by_rule!(contact, rule)
      expect(mark).to have_attributes(origin: 'lead_source', lead_source_id: source.id, origin_label: 'Site')

      source.destroy!

      expect(described_class.find(mark.id)).to have_attributes(active: true, lead_source_id: nil, origin_label: 'Site')
    end

    it 'does not mark again who was unmarked by hand' do
      described_class.mark_by_rule!(contact, rule)
      described_class.unmark!(contact, user)

      expect(described_class.mark_by_rule!(contact, rule)).to be_nil
      expect(contact.reload.crm_lead_mark).to have_attributes(active: false, unmarked_by_id: user.id)
    end
  end

  describe '.mark_by_prospector!' do
    it 'marks a contact found by the AI prospecting, with the name of the search, only once' do
      mark = described_class.mark_by_prospector!(contact, "  Dentistas   em\nCampinas ")

      expect(mark).to have_attributes(origin: 'prospector', origin_label: 'Dentistas em Campinas', status: 'new', temperature: nil)
      expect(described_class.mark_by_prospector!(contact, 'Outra busca')).to be_nil
    end

    it 'keeps the person who created it in Leads > Buscar empresas' do
      mark = described_class.mark_by_prospector!(contact, 'Serper/Busca manual: Dentistas em Campinas', user: user)

      expect(mark).to have_attributes(origin: 'prospector', marked_by_id: user.id, origin_label: 'Serper/Busca manual: Dentistas em Campinas')
    end
  end

  describe '.mark_manually!' do
    it 'marks, and marks again who was unmarked' do
      described_class.mark_by_rule!(contact, rule)
      described_class.unmark!(contact, user)

      mark = described_class.mark_manually!(contact, user)

      expect(mark).to have_attributes(active: true, origin: 'manual', rule_id: nil, origin_label: user.available_name, unmarked_at: nil)
      expect(described_class.count).to eq(1)
    end

    it 'keeps the origin of who is already a lead' do
      described_class.mark_by_rule!(contact, rule)

      expect(described_class.mark_manually!(contact, user).origin).to eq('rule')
    end
  end

  it 'does nothing when unmarking a contact that is not a lead' do
    expect { described_class.unmark!(contact, user) }.not_to change(described_class, :count)
  end

  it 'goes away with the contact' do
    described_class.mark_by_rule!(contact, rule)

    expect { contact.destroy! }.to change(described_class, :count).by(-1)
  end
end

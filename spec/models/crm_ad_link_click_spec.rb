require 'rails_helper'

RSpec.describe CrmAdLinkClick do
  let(:link) { create(:crm_ad_link) }

  it 'keeps what Google sends and drops everything else' do
    params = { c: '7001', g: '8001', ad: '{creative}', gclid: 'Cj0K-ab_12', wbraid: '<script>', gbraid: 'a' * 300, x: '1' }
    click = described_class.record!(link, params.with_indifferent_access)

    expect(click).to have_attributes(campaign_id: '7001', ad_group_id: '8001', creative_id: nil, gclid: 'Cj0K-ab_12', wbraid: nil, gbraid: nil)
    expect(click.code).to match(/\AG[A-Z2-9]{7}\z/)
    expect(link.reload.clicks_count).to eq(1)
  end

  it 'finds the codes of a text, whatever the case and what is around them' do
    expect(described_class.codes_in("oi\n\nRef: gabcdefg")).to eq(['GABCDEFG'])
    expect(described_class.codes_in('(GABCDEFG) GABCDEFG, G2345678.')).to eq(%w[GABCDEFG G2345678])
    expect(described_class.codes_in('GABCDEF XGABCDEFG GABCDEFGH GABCDEF1')).to eq([])
    expect(described_class.codes_in(nil)).to eq([])
  end

  it 'lets the clicks without a message go after 30 days' do
    old = create(:crm_ad_link_click, ad_link: link, created_at: 31.days.ago)
    recent = create(:crm_ad_link_click, ad_link: link, created_at: 29.days.ago)

    Internal::PruneCrmAdLinkClicksJob.perform_now

    expect(described_class.where(id: [old.id, recent.id])).to contain_exactly(recent)
    expect(link.reload.clicks_count).to eq(2)
  end
end

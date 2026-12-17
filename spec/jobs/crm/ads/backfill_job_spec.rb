require 'rails_helper'

RSpec.describe Crm::Ads::BackfillJob do
  it 'builds the ads from the messages already received, once' do
    message = create(:message, message_type: :incoming,
                               content_attributes: { referral: { source_type: 'ad', source_id: '5005', headline: 'Teste' } })
    create(:message, message_type: :incoming)

    described_class.perform_now
    described_class.perform_now

    ad = CrmAd.find_by(account_id: message.account_id, source_id: '5005')
    expect(ad).to have_attributes(headline: 'Teste', clicks_count: 1)
  end
end

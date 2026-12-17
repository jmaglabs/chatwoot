require 'rails_helper'

RSpec.describe CrmCampaignRecipient do
  it 'belongs to a campaign and a conversation, pending by default' do
    recipient = create(:crm_campaign_recipient)

    expect(recipient).to have_attributes(status: 'pending', error_code: nil, account_id: recipient.campaign.account_id)
    expect(recipient.campaign.recipients).to eq([recipient])
  end

  it 'keeps one row per conversation of a campaign' do
    recipient = create(:crm_campaign_recipient)

    expect do
      create(:crm_campaign_recipient, campaign: recipient.campaign, conversation: recipient.conversation)
    end.to raise_error(ActiveRecord::RecordNotUnique)
  end

  it 'refuses unknown statuses' do
    expect { build(:crm_campaign_recipient, status: 'lost') }.to raise_error(ArgumentError)
  end
end

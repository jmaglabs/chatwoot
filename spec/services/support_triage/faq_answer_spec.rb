require 'rails_helper'

RSpec.describe SupportTriage::FaqAnswer do
  let(:account) { create(:account) }
  let(:portal) { create(:portal, account: account) }
  let(:inbox) { create(:channel_api, account: account).inbox }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:question) { create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, content: 'opening hours') }
  let(:client) { instance_double(Crm::Ai::Client) }

  before do
    inbox.update!(portal: portal)
    # The account's own key, budget and usage log: always through the CRM AI client.
    allow(Crm::Ai::Client).to receive(:new).with(account: account, feature: 'faq_answer', conversation: conversation).and_return(client)
  end

  def answers(content)
    Crm::Ai::Result.success(content: content, usage: nil)
  end

  it 'sends only published articles from the pilot portal and returns the approved answer' do
    approved = create(:article, account: account, portal: portal, title: 'Opening hours', description: 'We open at 9 AM.')
    draft = create(:article, account: account, portal: portal, title: 'Draft opening hours', status: :draft)
    other = create(:article, account: account, portal: create(:portal, account: account), title: 'Other opening hours')
    allow(client).to receive(:chat) do |system:, prompt:, **|
      expect(system).to eq(described_class::INSTRUCTIONS)
      payload = JSON.parse(prompt)
      expect(payload.fetch('candidates').pluck('id')).to eq([approved.id])
      expect(payload.fetch('candidates').pluck('id')).not_to include(draft.id, other.id)
      answers(approved.id.to_s)
    end

    expect(described_class.new(question).perform).to eq('We open at 9 AM.')
  end

  it 'opens the way to human review if the model returns an answer outside the candidate list' do
    create(:article, account: account, portal: portal, title: 'Opening hours')
    allow(client).to receive(:chat).and_return(answers('Invented answer'))

    expect(described_class.new(question).perform).to be_nil
  end

  it 'opens the way to human review when the account has no AI key' do
    create(:article, account: account, portal: portal, title: 'Opening hours')
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.blocked(:provider_missing, usage: nil))

    expect(described_class.new(question).perform).to be_nil
  end
end

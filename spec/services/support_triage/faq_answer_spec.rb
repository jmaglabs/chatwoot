require 'rails_helper'

RSpec.describe SupportTriage::FaqAnswer do
  let(:account) { create(:account) }
  let(:portal) { create(:portal, account: account) }
  let(:inbox) { create(:channel_api, account: account).inbox }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:question) { create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, content: 'opening hours') }
  let(:chat) { instance_double(RubyLLM::Chat) }
  let(:context) { instance_double(RubyLLM::Context, chat: chat) }

  around do |example|
    with_modified_env(CRM_TRIAGE_PILOT_OPENAI_API_KEY: 'test-provider-key') { example.run }
  end

  before do
    inbox.update!(portal: portal)
    allow(Llm::Config).to receive(:with_api_key).and_yield(context)
    allow(chat).to receive(:with_instructions)
  end

  it 'sends only published articles from the pilot portal and returns the approved answer' do
    approved = create(:article, account: account, portal: portal, title: 'Opening hours', description: 'We open at 9 AM.')
    draft = create(:article, account: account, portal: portal, title: 'Draft opening hours', status: :draft)
    other = create(:article, account: account, portal: create(:portal, account: account), title: 'Other opening hours')
    allow(chat).to receive(:ask) do |input|
      payload = JSON.parse(input)
      expect(payload.fetch('candidates').pluck('id')).to eq([approved.id])
      expect(payload.fetch('candidates').pluck('id')).not_to include(draft.id, other.id)
      instance_double(RubyLLM::Message, content: approved.id.to_s)
    end

    expect(described_class.new(question).perform).to eq('We open at 9 AM.')
  end

  it 'opens the way to human review if the model returns an answer outside the candidate list' do
    create(:article, account: account, portal: portal, title: 'Opening hours')
    allow(chat).to receive(:ask).and_return(instance_double(RubyLLM::Message, content: 'Invented answer'))

    expect(described_class.new(question).perform).to be_nil
  end
end

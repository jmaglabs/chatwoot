require 'rails_helper'

RSpec.describe Crm::Chatbots::Versions do
  let(:chatbot) { create(:crm_chatbot) }
  let(:user) { create(:user, account: chatbot.account) }
  let(:versions) { described_class.new(chatbot, user: user) }

  def flow(text)
    { 'triggers' => [{ 'type' => 'any_message' }], 'start' => 'b1', 'blocks' => [{ 'id' => 'b1', 'type' => 'message', 'text' => text }] }
  end

  it 'keeps the draft away from customers until it is published' do
    versions.save_draft!(flow('Um'))
    expect(chatbot.reload).to have_attributes(published_version: nil, draft_saved_by: user, current_flow: flow('Um'))

    versions.publish!
    versions.save_draft!(flow('Dois'))
    expect(chatbot.reload.published_version).to have_attributes(number: 1, flow: flow('Um'), user: user)
    expect(chatbot.current_flow).to eq(flow('Dois'))

    versions.publish!
    expect(chatbot.reload).to have_attributes(draft: nil, draft_saved_by: nil)
    expect(chatbot.published_version).to have_attributes(number: 2, flow: flow('Dois'))
  end

  it 'makes no new version when nothing changed' do
    versions.save_draft!(flow('Um'))
    2.times { versions.publish! }
    expect(chatbot.versions.count).to eq(1)
  end

  it 'says what is missing instead of publishing' do
    versions.save_draft!(flow(''))

    expect { versions.publish! }.to raise_error(described_class::Invalid) do |error|
      expect(error.problems).to eq([{ block_id: 'b1', message: I18n.t('crm_chatbots.errors.text_blank') }])
    end
    expect(chatbot.reload).to have_attributes(published_version: nil, draft: flow(''))
  end

  it 'brings an old version back as the draft' do
    %w[Um Dois].each do |text|
      versions.save_draft!(flow(text))
      versions.publish!
    end

    versions.restore!(chatbot.versions.find_by!(number: 1))
    expect(chatbot.reload.draft).to eq(flow('Um'))
    expect(chatbot.published_version.number).to eq(2)

    versions.discard_draft!
    expect(chatbot.reload.current_flow).to eq(flow('Dois'))
  end

  it 'cleans old versions up, but not the ones in use' do
    stub_const("#{described_class}::KEEP", 2)
    conversation = create(:conversation, account: chatbot.account)
    5.times do |number|
      versions.save_draft!(flow(number.to_s))
      versions.publish!
      CrmChatbotRun.create!(account: chatbot.account, chatbot: chatbot, version: chatbot.published_version, conversation: conversation) if number == 1
    end

    expect(chatbot.versions.order(:number).pluck(:number)).to eq([2, 4, 5])
  end
end

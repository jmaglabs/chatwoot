require 'rails_helper'

RSpec.describe CrmChatbot do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:flow) { build(:crm_chatbot_version).flow }

  it 'needs a name that no other chatbot of the account has' do
    create(:crm_chatbot, account: account, name: 'Vendas')
    expect(build(:crm_chatbot, account: account, name: ' vendas ').tap(&:valid?).errors[:name]).to eq([I18n.t('crm_chatbots.errors.name_taken')])
    expect(build(:crm_chatbot, account: account, name: ' ').tap(&:valid?).errors[:name]).to eq([I18n.t('crm_chatbots.errors.name_blank')])
    expect(build(:crm_chatbot, name: 'Vendas')).to be_valid
  end

  it 'only answers when it is on, published and in the inbox' do
    chatbot = create(:crm_chatbot, account: account, inbox: inbox)
    expect(inbox.chatbot_active?).to be(false)
    chatbot.update!(published_version: create(:crm_chatbot_version, chatbot: chatbot))
    expect(inbox.chatbot_active?).to be(true)
    expect(inbox.active_bot?).to be(true)
    chatbot.update!(enabled: false)
    expect(inbox.chatbot_active?).to be(false)
  end

  it 'tells who answers in the inbox' do
    expect(inbox.automation_mode).to be_nil
    chatbot = create(:crm_chatbot, account: account, inbox: inbox, flow: flow)
    expect(inbox.automation_mode).to eq('chatbot')
    create(:crm_ai_agent, account: account).crm_ai_agent_inboxes.create!(inbox: inbox)
    expect(inbox.automation_mode).to eq('chatbot_and_ai')
    chatbot.destroy!
    expect(inbox.automation_mode).to eq('crm_ai_agents')
  end

  it 'does not share an inbox with an external bot, in either order' do
    create(:agent_bot_inbox, inbox: inbox, account: account)
    link = create(:crm_chatbot, account: account).chatbot_inboxes.build(inbox: inbox)
    expect(link).not_to be_valid
    expect(link.errors[:inbox_id].join).to include('Agent Bot')

    other = create(:inbox, account: account)
    create(:crm_chatbot, account: account, inbox: other)
    expect(other.conflicting_bot_provider(:agent_bot)).to eq(I18n.t('errors.inboxes.chatbot_provider'))
    expect(other.conflicting_bot_provider(:crm_ai_agents)).to be_nil
  end

  it 'refuses an inbox of another account' do
    expect(create(:crm_chatbot, account: account).chatbot_inboxes.build(inbox: create(:inbox))).not_to be_valid
  end

  it 'ends its conversations when it is deleted or leaves the inbox' do
    chatbot = create(:crm_chatbot, account: account, inbox: inbox, flow: flow)
    conversation = create(:conversation, account: account, inbox: inbox)
    run = CrmChatbotRun.create!(account: account, chatbot: chatbot, version: chatbot.published_version, conversation: conversation)

    expect { chatbot.chatbot_inboxes.destroy_all }.to have_enqueued_job(Inboxes::ReleaseBotConversationsJob)
    expect(run.reload).to have_attributes(status: 'cancelled', end_reason: 'chatbot_left_inbox')

    chatbot.chatbot_inboxes.create!(inbox: inbox)
    expect { chatbot.destroy! }.to have_enqueued_job(Inboxes::ReleaseBotConversationsJob)
    expect([CrmChatbotRun.count, CrmChatbotVersion.count, CrmChatbotInbox.count]).to eq([0, 0, 0])
  end

  it 'has one run in progress per conversation' do
    chatbot = create(:crm_chatbot, account: account, flow: flow)
    conversation = create(:conversation, account: account)
    attributes = { account: account, chatbot: chatbot, conversation: conversation }
    CrmChatbotRun.create!(**attributes, status: :completed)
    CrmChatbotRun.create!(**attributes)
    expect { CrmChatbotRun.create!(**attributes) }.to raise_error(ActiveRecord::RecordNotUnique)
  end
end

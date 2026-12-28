require 'rails_helper'

# A chatbot in an Instagram inbox, from the customer's message to the call to
# Instagram, with the real listener, jobs and queue.
RSpec.describe Crm::Chatbots::Runner do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:inbox) { create(:channel_instagram, account: account).inbox }
  let(:contact) { create(:contact, account: account, name: 'Ana Souza', additional_attributes: { 'social_instagram_user_name' => 'ana' }) }
  let(:contact_inbox) { create(:contact_inbox, contact: contact, inbox: inbox, source_id: 'igsid-1') }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact, contact_inbox: contact_inbox) }
  let(:run) { CrmChatbotRun.find_by(conversation: conversation) }
  let(:profile_url) { %r{\Ahttps://graph\.instagram\.com/v[\d.]+/igsid-1} }
  let(:sent) { [] }

  before do
    stub_request(:post, %r{/messages\?}).to_return do |request|
      sent << Rack::Utils.parse_nested_query(request.body)
      { status: 200, body: { message_id: "mid-#{sent.size}" }.to_json, headers: { 'Content-Type' => 'application/json' } }
    end
  end

  def chatbot(triggers, *blocks)
    blocks = blocks.map(&:deep_stringify_keys)
    create(:crm_chatbot, account: account, inbox: inbox,
                         flow: { 'triggers' => triggers.map(&:stringify_keys), 'start' => blocks.first['id'], 'blocks' => blocks })
  end

  def work
    ours = ->(job) { job['job_class'].to_s.match?(/\A(Crm::|SendReplyJob)/) }
    due = ->(job) { job[:at].nil? || job[:at] <= Time.current.to_f }
    perform_enqueued_jobs(only: ours, at: Time.current) while enqueued_jobs.any? { |job| ours.call(job) && due.call(job) }
  end

  def customer(text, **attributes)
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, sender: contact,
                     content: text, content_attributes: attributes)
    travel 5.seconds
    work
  end

  def follows(answer, status: 200)
    body = status == 200 ? { is_user_follow_business: answer, id: 'igsid-1' } : { error: { message: 'no', code: 230 } }
    stub_request(:get, profile_url).to_return(status: status, body: body.to_json, headers: { 'Content-Type' => 'application/json' })
  end

  around { |example| travel_to(Time.zone.local(2026, 12, 19, 10)) { example.run } }

  describe 'stories' do
    before do
      chatbot([{ type: 'story_reply' }], { id: 'a', type: 'question', text: 'Gostou do story?', answer_type: 'text' })
      chatbot([{ type: 'story_mention' }], { id: 'b', type: 'question', text: 'Obrigado por marcar a gente!', answer_type: 'text' })
      chatbot([{ type: 'keyword', match: 'contains', keywords: %w[mentioned preço] }],
              { id: 'c', type: 'question', text: 'Preços', answer_type: 'text' })
      chatbot([{ type: 'any_message' }], { id: 'd', type: 'question', text: 'Oi', answer_type: 'text' })
    end

    it 'starts with the answer to a story' do
      customer('que lindo', story_id: '1', image_type: 'ig_story_reply')
      expect(run.chatbot_id).to eq(CrmChatbot.first.id)
    end

    it 'starts with a mention, without reading its text as words of the customer' do
      customer('ana mentioned you in the story:', story_id: '1', image_type: 'story_mention')
      expect(run.chatbot_id).to eq(CrmChatbot.second.id)
    end

    it 'prefers a keyword written in the answer to a story' do
      customer('qual o preço?', story_id: '1', image_type: 'ig_story_reply')
      expect(run.chatbot_id).to eq(CrmChatbot.third.id)
    end

    it 'does not take a mention for the answer to a question' do
      customer('oi')
      expect { customer('ana mentioned you in the story:', image_type: 'story_mention') }.not_to(change { [run.reload.state, sent.size] })
    end
  end

  describe 'buttons' do
    before do
      chatbot([{ type: 'any_message' }], { id: 'm', type: 'menu', text: 'Escolha', options: [{ title: 'Catálogo', next: 'q' }, { title: 'Preços' }] },
              { id: 'q', type: 'question', text: 'Qual linha?', answer_type: 'text' })
    end

    it 'sends them to Instagram and goes on with the one the customer tapped', :aggregate_failures do
      customer('oi')
      expect(sent.first['recipient']).to eq('id' => 'igsid-1')
      expect(JSON.parse(sent.first['message'])).to eq(
        'text' => "Escolha\n\n1. Catálogo\n2. Preços",
        'quick_replies' => [{ 'content_type' => 'text', 'title' => 'Catálogo', 'payload' => 'Catálogo' },
                            { 'content_type' => 'text', 'title' => 'Preços', 'payload' => 'Preços' }]
      )

      customer('Catálogo')
      expect(sent.last['message']).to eq('text' => 'Qual linha?')
    end

    it 'leaves out the options without a title, and sends only the text when none has one' do
      [[{ title: ' ' }, { title: 'Catálogo' }], [{ title: '' }]].each do |items|
        create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing, content: 'Escolha',
                         content_type: 'input_select', content_attributes: { items: items })
        work
      end

      expect(JSON.parse(sent.first['message'])['quick_replies'].pluck('title')).to eq(['Catálogo'])
      expect(sent.last['message'].keys).to eq(['text'])
    end
  end

  describe 'asking to follow' do
    before do
      chatbot([{ type: 'keyword', match: 'contains', keywords: ['quero'] }],
              { id: 'c', type: 'condition', match: 'all', rules: [{ type: 'instagram_follow', operator: 'follows' }], next: 'q', else_next: 'm' },
              { id: 'm', type: 'menu', text: 'Siga a gente', options: [{ title: 'Já segui', next: 'c' }] },
              { id: 'q', type: 'question', text: 'Aqui está!', answer_type: 'text' })
    end

    it 'asks who does not follow and delivers as soon as they do', :aggregate_failures do
      follows(false)
      customer('eu quero')
      expect(sent.last['message']).to include('Siga a gente')
      expect(contact.reload.additional_attributes).to eq('social_instagram_user_name' => 'ana', 'social_instagram_is_user_follow_business' => false)

      follows(true)
      customer('Já segui')
      expect(sent.last['message']).to eq('text' => 'Aqui está!')
    end

    it 'delivers when Instagram does not tell' do
      follows(nil, status: 400)
      customer('eu quero')
      expect(sent.last['message']).to eq('text' => 'Aqui está!')
    end

    it 'keeps the last answer when Instagram does not tell' do
      contact.update!(additional_attributes: { 'social_instagram_is_user_follow_business' => false })
      stub_request(:get, profile_url).to_timeout
      customer('eu quero')
      expect(sent.last['message']).to include('Siga a gente')
    end
  end

  describe 'the answer to what an automation sent about a comment' do
    let(:inbox) { create(:channel_instagram, account: account, auth_type: :unified_login).inbox }
    let(:conversation) do
      comment = create(:instagram_comment, instagram_post: create(:instagram_post, inbox: inbox), from_external_id: 'igsid-1')
      Instagram::Comments::PrivateReplyService.new(comment: comment).perform('Quer o catálogo?').conversation
    end

    before do
      contact_inbox
      stub_request(:post, %r{/#{inbox.channel.instagram_id}/messages})
        .to_return(status: 200, body: { recipient_id: 'igsid-1', message_id: 'mid-comment' }.to_json,
                   headers: { 'Content-Type' => 'application/json' })
      chatbot([{ type: 'keyword', match: 'contains', keywords: ['quero'] }], { id: 'q', type: 'question', text: 'Qual linha?', answer_type: 'text' })
    end

    it 'goes on with the chatbot of the keyword' do
      customer('quero')
      expect(run.reload).to be_present
      expect(conversation.reload).to be_pending
    end

    it 'does the same when new conversations wait for the team', :aggregate_failures do
      account.update!(new_conversations_pending: true)
      expect(conversation).to be_snoozed
      customer('quero')
      expect(run).to be_present
      expect(conversation.reload).to be_pending
    end

    it 'leaves it with who took it' do
      account.update!(new_conversations_pending: true)
      conversation.update!(assignee: create(:user, account: account))
      customer('quero')
      expect(run).to be_nil
      expect(conversation.reload).to be_open
    end
  end

  it 'does not ask Instagram about the follow when no chatbot needs it' do
    request = follows(true)
    chatbot([{ type: 'any_message' }], { id: 'q', type: 'question', text: 'Oi', answer_type: 'text' })
    customer('oi')
    expect(sent.size).to eq(1)
    expect(request).not_to have_been_requested
  end
end

require 'rails_helper'

RSpec.describe Instagram::Comments::AutomationService do
  let(:channel) { create(:channel_instagram, auth_type: 'unified_login', instagram_id: 'ig-1', provider_name: 'minhaloja', expires_at: nil) }
  let(:inbox) { channel.inbox }
  let(:instagram_post) { create(:instagram_post, inbox: inbox) }
  let(:comment) { create(:instagram_comment, instagram_post: instagram_post, external_id: 'c1', text: 'Quero!') }
  let!(:direct) { stub_graph('ig-1/messages', recipient_id: 'person-1', message_id: 'mid-1') }
  let!(:public_reply) { stub_graph('c1/replies', id: 'r1') }

  def stub_graph(path, status: 200, **answer)
    stub_request(:post, "#{channel.base_uri}/#{path}").to_return_json(status: status, body: answer)
  end

  def automation(**)
    create(:instagram_comment_automation, inbox: inbox, **)
  end

  def answer(target = comment)
    described_class.new(comment: target).perform
  end

  def message_body(message)
    hash_including(recipient: { comment_id: 'c1' }, message: message)
  end

  it 'sends the direct and one of the public replies, with the name of who commented' do
    rule = automation(public_replies: ['Te chamei no direct, @{usuario}!'])

    expect(answer).to be_nil

    expect(direct.with(body: message_body(text: 'Oi, maria! Aqui está.'))).to have_been_made.once
    expect(public_reply.with(body: { message: 'Te chamei no direct, @maria!' })).to have_been_made.once
    run = rule.runs.sole
    expect(run).to have_attributes(status: 'done', error_code: nil, person_external_id: 'person-1')
    expect(comment.reload).not_to be_awaiting_reply
  end

  it 'keeps the direct in a snoozed conversation without a person, and counts it as an automated message' do
    rule = automation

    answer

    conversation = inbox.conversations.sole
    expect(conversation).to have_attributes(status: 'snoozed', assignee_id: nil)
    expect(conversation.messages.outgoing.sole).to have_attributes(content: 'Oi, maria! Aqui está.', sender: nil, source_id: 'mid-1')
    expect(CrmOutboundMessage.sent.sole).to have_attributes(source_type: 'instagram_comment', source_id: rule.runs.sole.id, inbox_id: inbox.id)
  end

  describe 'when the person answers the direct' do
    let(:agent) { create(:user, account: inbox.account) }

    def answer_direct(conversation = inbox.conversations.sole)
      create(:message, conversation: conversation, inbox: inbox, account: inbox.account, message_type: :incoming)
      conversation.reload
    end

    it 'opens the conversation' do
      automation
      answer

      expect(answer_direct).to have_attributes(status: 'open', assignee_id: nil)
    end

    it 'leaves the conversation pending, with nobody, when the new ones are born pending' do
      inbox.account.update!(new_conversations_pending: true)
      automation
      answer

      expect(answer_direct).to have_attributes(status: 'pending', assignee_id: nil)
    end

    it 'changes nothing in the conversation that someone already has' do
      contact_inbox = create(:contact_inbox, inbox: inbox, source_id: 'person-1')
      conversation = create(:conversation, account: inbox.account, inbox: inbox, contact: contact_inbox.contact, contact_inbox: contact_inbox,
                                           status: :open, assignee: agent)
      inbox.account.update!(new_conversations_pending: true)
      automation
      answer

      expect(inbox.messages.outgoing.sole.conversation).to eq(conversation)
      expect(answer_direct).to have_attributes(status: 'open', assignee_id: agent.id)
    end
  end

  describe 'when Instagram tells the same comment again while it is being answered' do
    let(:rule) { automation(public_replies: ['Te chamei no direct!']) }
    let(:repeated) { [] }
    let(:service_of_repeated) { described_class.new(comment: InstagramComment.find(comment.id)) }

    def repeat_during(path, **answer)
      stub_request(:post, "#{channel.base_uri}/#{path}").to_return do
        repeated << yield
        { status: 200, body: answer.to_json, headers: { 'Content-Type' => 'application/json' } }
      end
    end

    before { rule }

    it 'answers once, without an error, and the repeated one has nothing to do later' do
      sending = repeat_during('ig-1/messages', recipient_id: 'person-1', message_id: 'mid-1') { service_of_repeated.perform }

      expect(answer).to be_nil
      expect(repeated.sole).to be_within(5.seconds).of(1.minute.from_now)
      expect(service_of_repeated.perform).to be_nil

      expect(sending).to have_been_made.once
      expect(public_reply).to have_been_made.once
      expect(rule.runs.sole).to have_attributes(status: 'done', error_code: nil)
    end

    it 'replies in public once even when the lock is gone' do
      replying = repeat_during('c1/replies', id: 'r1') do
        Redis::Alfred.delete(format(described_class::COMMENT_LOCK_KEY, comment_id: comment.id))
        service_of_repeated.perform
      end

      answer

      expect(direct).to have_been_made.once
      expect(replying).to have_been_made.once
      expect(rule.runs.sole).to have_attributes(status: 'done', error_code: nil)
    end
  end

  describe 'links' do
    let(:buttons) { [{ title: 'Ver oferta', url: 'https://loja.test/oferta' }] }
    let(:template) do
      { attachment: { type: 'template', payload: { template_type: 'button', text: 'Oi, maria! Aqui está.',
                                                   buttons: [{ type: 'web_url', title: 'Ver oferta', url: 'https://loja.test/oferta' }] } } }
    end

    it 'go as buttons, and in the text of the conversation' do
      automation(direct_buttons: buttons)

      answer

      expect(direct.with(body: message_body(template))).to have_been_made.once
      expect(inbox.messages.sole.content).to eq("Oi, maria! Aqui está.\n\nVer oferta: https://loja.test/oferta")
    end

    it 'go in the text when Instagram refuses the buttons' do
      refused = stub_request(:post, "#{channel.base_uri}/ig-1/messages").with(body: message_body(template))
                                                                        .to_return_json(status: 400, body: { error: { code: 100 } })
      rule = automation(direct_buttons: buttons)

      answer

      expect(refused).to have_been_made.once
      expect(direct.with(body: message_body(text: "Oi, maria! Aqui está.\n\nVer oferta: https://loja.test/oferta"))).to have_been_made.once
      expect(rule.runs.sole.status).to eq('done')
    end
  end

  describe 'once per person' do
    let(:other_post) { create(:instagram_post, inbox: inbox) }
    let(:again) { create(:instagram_comment, instagram_post: instagram_post, text: 'Quero de novo') }
    let(:in_other_post) { create(:instagram_comment, instagram_post: other_post, text: 'Quero este') }

    it 'does not answer the same comment nor the same person twice' do
      automation

      [comment, comment, again, in_other_post].each { |item| answer(item) }

      expect(direct).to have_been_made.once
    end

    it 'answers the person again in another post when it is once per post' do
      rule = automation(once_per_post: true)

      [comment, again, in_other_post].each { |item| answer(item) }

      expect(rule.runs.map(&:instagram_comment)).to contain_exactly(comment, in_other_post)
    end

    it 'answers another person' do
      automation
      other = create(:instagram_comment, instagram_post: instagram_post, from_external_id: 'person-2', username: 'joao')

      [comment, other].each { |item| answer(item) }

      expect(direct).to have_been_made.twice
    end
  end

  describe 'what is not answered' do
    it 'is what the account itself wrote, a reply in a thread, and what the team already answered or hid' do
      automation
      [{ from_me: true }, { parent_external_id: 'c0' }, { answered_at: Time.current }, { hidden: true },
       { from_external_id: nil }, { from_external_id: 'lgpd-1' }].each do |attributes|
        answer(create(:instagram_comment, instagram_post: instagram_post, **attributes))
      end

      expect(InstagramCommentAutomationRun.count).to eq(0)
      expect(direct).not_to have_been_made
    end

    it 'is what came before the automation was turned on, or while it is off' do
      automation(enabled_at: Time.current)
      automation(enabled_at: nil)

      answer

      expect(direct).not_to have_been_made
    end

    it 'is any comment while the automated messages of the account are paused' do
      automation
      CrmSendSetting.for(inbox.account).tap { |settings| settings.pause(user: nil) }.save!

      answer

      expect(direct).not_to have_been_made
    end

    it 'is who is on the block list or asked not to get automated messages' do
      automation(public_replies: ['Oi!'])
      contact = create(:contact_inbox, inbox: inbox, source_id: 'person-1').contact
      CrmContactOptOut.mark!(contact, reason: 'manual')
      answer
      CrmContactOptOut.remove!(contact)
      ContactBlacklist.add!(contact)
      answer

      expect(direct).not_to have_been_made
      expect(public_reply).not_to have_been_made
    end
  end

  describe 'when it fails' do
    it 'does not promise the direct in public when the direct did not go' do
      stub_graph('ig-1/messages', status: 400, error: { code: 100 })
      rule = automation(public_replies: ['Te chamei no direct!'])

      expect(answer).to be_nil

      expect(rule.runs.sole).to have_attributes(status: 'failed', error_code: 'refused', direct_sent_at: nil)
      expect(public_reply).not_to have_been_made
      expect(comment.reload).to be_awaiting_reply
    end

    it 'does not send again when Instagram did not answer: it may have arrived' do
      sending = stub_request(:post, "#{channel.base_uri}/ig-1/messages").to_timeout
      automation(direct_buttons: [{ title: 'Ver', url: 'https://loja.test' }])

      expect(answer).to be_nil
      answer

      expect(sending).to have_been_made.once
    end

    it 'waits and continues from where it stopped when Instagram asks to wait' do
      stub_graph('c1/replies', status: 400, error: { code: 4 })
      rule = automation(public_replies: ['Oi!'])

      freeze_time { expect(answer).to eq(10.minutes.from_now) }
      expect(rule.runs.sole.status).to eq('waiting')

      stub_graph('c1/replies', id: 'r1')
      expect(answer).to be_nil

      expect(direct).to have_been_made.once
      expect(rule.runs.sole).to have_attributes(status: 'done', error_code: nil)
    end

    it 'gives up after some attempts, and stops waiting when it is turned off' do
      stub_graph('ig-1/messages', status: 400, error: { code: 4 })
      rule = automation

      expect(Array.new(5) { answer }.last).to be_nil
      expect(rule.runs.sole).to have_attributes(status: 'failed', error_code: 'rate_limited')

      other = create(:instagram_comment, instagram_post: instagram_post, from_external_id: 'person-2')
      answer(other)
      rule.update!(enabled_at: nil)
      expect(described_class.new(comment: other.reload).perform).to be_nil
      expect(other.automation_run.error_code).to eq('automation_off')
    end
  end

  describe 'with the safety brakes of the inbox on' do
    it 'respects the cap of the inbox and says when to try again' do
      CrmSendGuard.create!(inbox: inbox, enabled: true, hourly_cap: 1)
      automation
      other = create(:instagram_comment, instagram_post: instagram_post, from_external_id: 'person-2')

      answer
      try_again_at = answer(other)

      expect(direct).to have_been_made.once
      expect(try_again_at).to be_within(1.minute).of(1.hour.from_now)
      expect(other.reload.automation_run.status).to eq('waiting')
    end
  end

  it 'sends only the direct in a live, where Instagram takes no public reply' do
    comment.update!(live: true)
    automation(name: 'Só pública', direct_text: nil, public_replies: ['Oi!'])
    rule = automation(public_replies: ['Oi!'])

    answer

    expect(rule.runs.sole.status).to eq('done')
    expect(public_reply).not_to have_been_made
  end

  describe 'with the AI' do
    let(:client) { instance_double(Crm::Ai::Client) }

    before { allow(Crm::Ai::Client).to receive(:new).and_return(client) }

    def ai_answers(topic: 'other', reply: 'Temos sim, maria!')
      allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: { topic: topic, reply: reply }.to_json, usage: nil))
    end

    def ai_automation(mode = 'auto', **)
      automation(ai_mode: mode, public_replies: ['Texto pronto'], **)
    end

    it 'publishes the reply of the AI in place of the ready texts, with the direct' do
      ai_answers
      rule = ai_automation(ai_instructions: 'Entregamos em todo o Brasil.')

      answer

      expect(client).to have_received(:chat).with(hash_including(prompt: include('Quero!'), system: include('Entregamos em todo o Brasil.')))
      expect(public_reply.with(body: { message: 'Temos sim, maria!' })).to have_been_made.once
      expect(direct).to have_been_made.once
      expect(rule.runs.sole).to have_attributes(status: 'done', ai_reply: 'Temos sim, maria!', needs_approval: false)
    end

    it 'only keeps the reply in the suggestion mode, and does not ask the AI again' do
      ai_answers
      rule = ai_automation('suggest')

      2.times { answer(InstagramComment.find(comment.id)) }

      expect(client).to have_received(:chat).once
      [direct, public_reply].each { |request| expect(request).not_to have_been_made }
      expect(rule.runs.sole).to have_attributes(status: 'to_approve', ai_reply: 'Temos sim, maria!')
    end

    it 'leaves to the team the chosen topics, and answers the others' do
      ai_answers(topic: 'complaint', reply: 'Sentimos muito!')
      rule = ai_automation(ai_human_topics: ['complaint'])
      answer
      expect(rule.runs.sole).to have_attributes(status: 'for_team', error_code: 'ai_complaint', ai_reply: nil)
      expect(direct).not_to have_been_made

      ai_answers(topic: 'price')
      other = create(:instagram_comment, instagram_post: instagram_post, external_id: 'c1-b', from_external_id: 'person-2')
      stub_graph('c1-b/replies', id: 'r2')
      answer(other)
      expect(other.reload.automation_run.status).to eq('done')
    end

    it 'leaves to the team what the AI does not know, and a reply with a link' do
      ['', nil, ['a'], 'Veja em https://inventado.test', 'Olha bit.ly/abc', 'Chama no wa.me/5511999999999',
       'Compre em loja-falsa.com.br!', 'Compre em lojá.com'].each_with_index do |reply, index|
        ai_answers(reply: reply)
        target = create(:instagram_comment, instagram_post: instagram_post, from_external_id: "person-#{index}")
        ai_automation
        answer(target)
        expect(target.reload.automation_run).to have_attributes(status: 'for_team', error_code: 'ai_unsure')
      end
      expect(direct).not_to have_been_made
    end

    it 'does not take a price or the end of a sentence for a link' do
      reply = 'Custa R$ 10.50 no site. Obrigada, maria!'
      ai_answers(reply: reply)
      rule = ai_automation
      answer
      expect(rule.runs.sole).to have_attributes(status: 'done', ai_reply: reply)
    end

    it 'stops asking the AI at the limit of the day' do
      ai_answers
      ai_automation(ai_daily_limit: 1)
      other = create(:instagram_comment, instagram_post: instagram_post, from_external_id: 'person-2')

      [comment, other].each { |item| answer(item) }

      expect(client).to have_received(:chat).once
      expect(other.reload.automation_run).to have_attributes(status: 'for_team', error_code: 'ai_limit')
    end

    it 'sends nothing when the AI fails, is not available or answers something else' do
      results = { Crm::Ai::Result.failure(:timeout, usage: nil) => 'ai_error', Crm::Ai::Result.blocked(:over_budget, usage: nil) => 'ai_unavailable',
                  Crm::Ai::Result.success(content: 'Claro!', usage: nil) => 'ai_error' }
      ai_automation
      results.each_with_index do |(result, code), index|
        allow(client).to receive(:chat).and_return(result)
        target = create(:instagram_comment, instagram_post: instagram_post, from_external_id: "person-#{index}")
        answer(target)
        expect(target.reload.automation_run).to have_attributes(status: 'failed', error_code: code)
      end
      expect(direct).not_to have_been_made
    end

    it 'does not ask the AI about a person it is blocked for' do
      contact = create(:contact_inbox, inbox: inbox, source_id: 'person-1').contact
      CrmContactAiBlock.block!(contact)
      rule = ai_automation

      answer

      expect(rule.runs.sole.error_code).to eq('ai_contact_blocked')
    end

    it 'sends nothing when someone of the team answered while the AI was writing' do
      allow(client).to receive(:chat) do
        InstagramComment.find(comment.id).update!(answered_at: Time.current)
        Crm::Ai::Result.success(content: { topic: 'other', reply: 'Oi!' }.to_json, usage: nil)
      end
      rule = ai_automation

      answer

      expect(rule.runs.sole.error_code).to eq('answered_by_team')
      [direct, public_reply].each { |request| expect(request).not_to have_been_made }
    end
  end
end

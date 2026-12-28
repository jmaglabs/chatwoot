require 'rails_helper'

describe Messages::Facebook::MessageBuilder do
  subject(:message_builder) { described_class.new(incoming_fb_text_message, facebook_channel.inbox).perform }

  before do
    stub_request(:post, /graph.facebook.com/)
  end

  let!(:facebook_channel) { create(:channel_facebook_page) }
  let!(:message_object) { build(:incoming_fb_text_message).to_json }
  let!(:incoming_fb_text_message) { Integrations::Facebook::MessageParser.new(message_object) }
  let(:fb_object) { double }

  describe '#perform' do
    it 'creates contact and message for the facebook inbox' do
      allow(Koala::Facebook::API).to receive(:new).and_return(fb_object)
      allow(fb_object).to receive(:get_object).and_return(
        {
          first_name: 'Jane',
          last_name: 'Dae',
          account_id: facebook_channel.inbox.account_id,
          profile_pic: 'https://chatwoot-assets.local/sample.png'
        }.with_indifferent_access
      )
      message_builder

      contact = facebook_channel.inbox.contacts.first
      message = facebook_channel.inbox.messages.first

      expect(contact.name).to eq('Jane Dae')
      expect(message.content).to eq('facebook message')
    end

    it 'keeps once a message that Meta sends twice' do
      stub_request(:get, /graph.facebook.com/).to_return_json(body: { first_name: 'Jane' })

      2.times { described_class.new(incoming_fb_text_message, Inbox.find(facebook_channel.inbox.id)).perform }

      expect(facebook_channel.inbox.messages.pluck(:content)).to eq(['facebook message'])
    end

    it 'uses the full profile name when separate name fields are absent' do
      allow(Koala::Facebook::API).to receive(:new).and_return(fb_object)
      allow(fb_object).to receive(:get_object).and_return({ name: 'Sample Customer' }.with_indifferent_access)

      message_builder

      expect(facebook_channel.inbox.contacts.first.name).to eq('Sample Customer')
    end

    it 'does not add a placeholder surname to a single-part name' do
      allow(Koala::Facebook::API).to receive(:new).and_return(fb_object)
      allow(fb_object).to receive(:get_object).and_return({ first_name: 'SingleName' }.with_indifferent_access)

      message_builder

      expect(facebook_channel.inbox.contacts.first.name).to eq('SingleName')
    end

    it 'increments channel authorization_error_count when error is thrown' do
      allow(Koala::Facebook::API).to receive(:new).and_return(fb_object)
      allow(fb_object).to receive(:get_object).and_raise(Koala::Facebook::AuthenticationError.new(500, 'Error validating access token'))
      message_builder

      expect(facebook_channel.authorization_error_count).to eq(2)
    end

    it 'raises exception for non profile account' do
      allow(Koala::Facebook::API).to receive(:new).and_return(fb_object)
      allow(fb_object).to receive(:get_object).and_raise(Koala::Facebook::ClientError.new(400, '',
                                                                                          {
                                                                                            'type' => 'OAuthException',
                                                                                            'message' => '(#100) No profile available for this user.',
                                                                                            'error_subcode' => 2_018_218,
                                                                                            'code' => 100
                                                                                          }))
      message_builder

      contact = facebook_channel.inbox.contacts.first
      expect(facebook_channel.inbox.reload.contacts.count).to eq(1)
      expect(contact.name).to eq('3383290475046708')
    end

    context 'when Meta does not tell the name of the person' do
      let(:inbox) { facebook_channel.inbox }
      let(:person_id) { '3383290475046708' }
      let(:contact) { inbox.contacts.first }

      def meta_answers(status: 200, **body)
        stub_request(:get, %r{graph.facebook.com/.*#{person_id}}).to_return_json(status: status, body: body)
      end

      def person_writes(mid)
        build_from({ sender: { id: person_id }, recipient: { id: facebook_channel.page_id }, message: { mid: mid, text: 'Oi' } })
      end

      def build_from(event, **)
        message = Integrations::Facebook::MessageParser.new({ messaging: event }.to_json)
        described_class.new(message, Inbox.find(inbox.id), **).perform
      end

      it 'names the contact by the id' do
        meta_answers
        person_writes('m1')

        expect(contact.name).to eq(person_id)
      end

      it 'names the contact by the id in a message sent by the page' do
        meta_answers
        event = { sender: { id: facebook_channel.page_id }, recipient: { id: person_id }, message: { mid: 'm1', text: 'Olá', is_echo: true } }
        build_from(event, outgoing_echo: true)

        expect(contact.name).to eq(person_id)
      end

      it 'keeps the message, and tells no error, when the app has no access to the profile yet' do
        meta_answers(status: 400, error: { message: 'Unsupported get request.', type: 'GraphMethodException', code: 100, error_subcode: 33 })
        expect(ChatwootExceptionTracker).not_to receive(:new)

        person_writes('m1')

        expect(contact.name).to eq(person_id)
        expect(inbox.messages.pluck(:content)).to eq(['Oi'])
      end

      it 'puts the name and the photo in the next message, once Meta tells them' do
        meta_answers
        person_writes('m1')
        meta_answers(first_name: 'Jane', last_name: 'Dae', profile_pic: 'https://chatwoot-assets.local/sample.png')

        expect { person_writes('m2') }.to have_enqueued_job(Avatar::AvatarFromUrlJob).with(contact, 'https://chatwoot-assets.local/sample.png')

        expect(contact.reload.name).to eq('Jane Dae')
        expect(inbox.contacts.count).to eq(1)
      end

      it 'keeps the name the team typed' do
        meta_answers
        person_writes('m1')
        contact.update!(name: 'Cliente da loja')
        meta_answers(first_name: 'Jane', last_name: 'Dae', profile_pic: 'https://chatwoot-assets.local/sample.png')

        expect { person_writes('m2') }.not_to have_enqueued_job(Avatar::AvatarFromUrlJob)

        expect(contact.reload.name).to eq('Cliente da loja')
      end
    end

    it 'marks echo messages as external echo messages' do
      allow(Koala::Facebook::API).to receive(:new).and_return(fb_object)
      allow(fb_object).to receive(:get_object).and_return(
        {
          first_name: 'Jane',
          last_name: 'Dae',
          account_id: facebook_channel.inbox.account_id,
          profile_pic: 'https://chatwoot-assets.local/sample.png'
        }.with_indifferent_access
      )

      echo_message_object = {
        messaging: {
          sender: { id: facebook_channel.page_id },
          recipient: { id: '3383290475046708' },
          message: { mid: 'm_echo_1', text: 'Echo testing', is_echo: true, app_id: '263902037430900' }
        }
      }.to_json
      echo_message = Integrations::Facebook::MessageParser.new(echo_message_object)

      described_class.new(echo_message, facebook_channel.inbox, outgoing_echo: true).perform

      message = facebook_channel.inbox.messages.find_by(source_id: 'm_echo_1')
      expect(message).to be_present
      expect(message.message_type).to eq('outgoing')
      expect(message.sender).to be_nil
      expect(message.status).to eq('delivered')
      expect(message.content_attributes['external_echo']).to be true
    end

    context 'when message contains a reel attachment' do
      let(:reel_message_object) do
        {
          messaging: {
            sender: { id: '3383290475046708' },
            recipient: { id: facebook_channel.page_id },
            timestamp: 1_772_452_164_516,
            message: {
              mid: 'm_reel_test',
              attachments: [
                {
                  type: 'reel',
                  payload: {
                    url: 'https://www.facebook.com/reel/123456',
                    title: 'Test Reel Title',
                    reel_video_id: 123_456
                  }
                }
              ]
            }
          }
        }.to_json
      end
      let(:reel_message) { Integrations::Facebook::MessageParser.new(reel_message_object) }

      before do
        allow(Koala::Facebook::API).to receive(:new).and_return(fb_object)
        allow(fb_object).to receive(:get_object).and_return(
          { first_name: 'Jane', last_name: 'Dae', profile_pic: 'https://chatwoot-assets.local/sample.png' }.with_indifferent_access
        )
      end

      it 'creates an ig_reel attachment without downloading the file' do
        expect(Down).not_to receive(:download)
        described_class.new(reel_message, facebook_channel.inbox).perform

        message = facebook_channel.inbox.messages.find_by(source_id: 'm_reel_test')
        expect(message).to be_present
        expect(message.attachments.first.file_type).to eq('ig_reel')
        expect(message.attachments.first.external_url).to eq('https://www.facebook.com/reel/123456')
        expect(message.attachments.first.file.attached?).to be false
      end

      it 'sets the reel URL as message content' do
        described_class.new(reel_message, facebook_channel.inbox).perform

        message = facebook_channel.inbox.messages.find_by(source_id: 'm_reel_test')
        expect(message.content).to eq('https://www.facebook.com/reel/123456')
      end
    end

    context 'when message contains a sticker attachment' do
      let(:sticker_url) { 'https://scontent.xx.fbcdn.net/sticker.png' }
      let(:sticker_message_object) do
        {
          messaging: {
            sender: { id: '3383290475046708' },
            recipient: { id: facebook_channel.page_id },
            timestamp: 1_772_452_164_516,
            message: {
              mid: 'm_sticker_test',
              attachments: [
                { type: 'image', payload: { url: sticker_url } },
                { type: 'sticker', payload: { url: sticker_url } }
              ]
            }
          }
        }.to_json
      end
      let(:sticker_message) { Integrations::Facebook::MessageParser.new(sticker_message_object) }

      before do
        allow(Koala::Facebook::API).to receive(:new).and_return(fb_object)
        allow(fb_object).to receive(:get_object).and_return(
          { first_name: 'Jane', last_name: 'Dae', profile_pic: 'https://chatwoot-assets.local/sample.png' }.with_indifferent_access
        )
        stub_request(:get, sticker_url).to_return(status: 200, body: 'sticker_data', headers: { 'Content-Type' => 'image/png' })
      end

      it 'stores the sticker as a single image attachment' do
        described_class.new(sticker_message, facebook_channel.inbox).perform

        message = facebook_channel.inbox.messages.find_by(source_id: 'm_sticker_test')
        expect(message.attachments.count).to eq(1)
        expect(message.attachments.first.file_type).to eq('image')
        expect(message.attachments.first.external_url).to eq(sticker_url)
      end

      it 'keeps duplicate non-sticker attachments that share a URL' do
        duplicate_image_object = {
          messaging: {
            sender: { id: '3383290475046708' },
            recipient: { id: facebook_channel.page_id },
            message: {
              mid: 'm_duplicate_image_test',
              attachments: [
                { type: 'image', payload: { url: sticker_url } },
                { type: 'image', payload: { url: sticker_url } }
              ]
            }
          }
        }.to_json
        duplicate_image_message = Integrations::Facebook::MessageParser.new(duplicate_image_object)

        described_class.new(duplicate_image_message, facebook_channel.inbox).perform

        message = facebook_channel.inbox.messages.find_by(source_id: 'm_duplicate_image_test')
        expect(message.attachments.count).to eq(2)
      end
    end

    [
      {
        source_id: 'm_fallback_test',
        attachment: { type: 'fallback', title: 'Shared link', url: 'https://www.example.com/shared-link' },
        title: 'Shared link',
        url: 'https://www.example.com/shared-link'
      },
      {
        source_id: 'm_share_test',
        attachment: { type: 'share', title: 'Shared Facebook post', payload: { url: 'https://www.facebook.com/example/posts/123' } },
        title: 'Shared Facebook post',
        url: 'https://www.facebook.com/example/posts/123'
      },
      {
        source_id: 'm_post_test',
        attachment: { type: 'post', payload: { title: 'Shared post caption', url: 'https://www.facebook.com/example/posts/456' } },
        title: 'Shared post caption',
        url: 'https://www.facebook.com/example/posts/456'
      }
    ].each do |message_data|
      it "stores #{message_data[:attachment][:type]} attachments as fallback links" do
        allow(Koala::Facebook::API).to receive(:new).and_return(fb_object)
        allow(fb_object).to receive(:get_object).and_return(
          { first_name: 'Jane', last_name: 'Dae', profile_pic: 'https://chatwoot-assets.local/sample.png' }.with_indifferent_access
        )
        expect(Down).not_to receive(:download)

        message_object = {
          messaging: {
            sender: { id: '3383290475046708' },
            recipient: { id: facebook_channel.page_id },
            message: { mid: message_data[:source_id], attachments: [message_data[:attachment]] }
          }
        }.to_json
        message = Integrations::Facebook::MessageParser.new(message_object)

        described_class.new(message, facebook_channel.inbox).perform

        attachment = facebook_channel.inbox.messages.find_by(source_id: message_data[:source_id]).attachments.first
        expect(attachment.file_type).to eq('fallback')
        expect(attachment.fallback_title).to eq(message_data[:title])
        expect(attachment.external_url).to eq(message_data[:url])
      end
    end

    context 'when an ad brought the person' do
      let(:inbox) { facebook_channel.inbox }
      let(:click) do
        { ad_id: 987, source: 'ADS', type: 'OPEN_THREAD', ads_context_data: { ad_title: 'Promoção', photo_url: 'https://cdn.test/a.jpg' } }
      end
      let(:people) { { sender: { id: '3383290475046708' }, recipient: { id: facebook_channel.page_id } } }

      before do
        stub_request(:get, /graph.facebook.com/)
        clear_enqueued_jobs
      end

      def receive(event, **)
        described_class.new(Integrations::Facebook::MessageParser.new({ messaging: people.merge(event) }.to_json), inbox, **).perform
        inbox.messages.last.ad_referral
      end

      it 'keeps the ad told with the message, once in the conversation' do
        expect(receive({ message: { mid: 'm1', text: 'Oi', referral: click } }))
          .to eq('source_type' => 'ad', 'platform' => 'facebook', 'source_id' => '987', 'headline' => 'Promoção', 'image_url' => 'https://cdn.test/a.jpg')
        expect(receive({ message: { mid: 'm2', text: 'Oi', referral: click } })).to be_nil
      end

      it 'keeps the ad told with the tap on a button, and nothing for an m.me link' do
        expect(receive({ postback: { mid: 'm1', title: 'Começar', payload: 'x', referral: { ref: 'cupom', source: 'SHORTLINK' } } })).to be_nil
        expect(receive({ postback: { mid: 'm2', title: 'Começar', payload: 'x', referral: { ad_id: '987' } } }))
          .to eq('source_type' => 'ad', 'platform' => 'facebook', 'source_id' => '987')
      end

      it 'keeps the message when Messenger sends the ad in another shape' do
        expect(receive({ message: { mid: 'm1', text: 'Oi', referral: 'ADS' } })).to be_nil
        expect(receive({ message: { mid: 'm2', text: 'Oi', referral: [click] } })).to be_nil
        expect(inbox.messages.pluck(:source_id)).to contain_exactly('m1', 'm2')
      end

      it 'forgets the click that waited when the message brings its own ad' do
        Webhooks::FacebookReferralJob.perform_now({ messaging: people.merge(referral: click) }.to_json)

        expect(receive({ message: { mid: 'm1', text: 'Oi', referral: { ad_id: '555' } } })).to include('source_id' => '555')
        expect(receive({ message: { mid: 'm2', text: 'Oi' } })).to be_nil
      end

      it 'uses the click that waited when the message brings only a link' do
        Webhooks::FacebookReferralJob.perform_now({ messaging: people.merge(referral: click) }.to_json)

        expect(receive({ message: { mid: 'm1', text: 'Oi', referral: { ref: 'cupom', source: 'SHORTLINK' } } })).to include('source_id' => '987')
      end

      it 'puts the click of who already talks to the page in the next message they write' do
        Webhooks::FacebookReferralJob.perform_now({ messaging: people.merge(referral: click) }.to_json)
        expect(inbox.messages.count).to eq(0)

        echo = { sender: people[:recipient], recipient: people[:sender], message: { mid: 'm0', text: 'Olá', is_echo: true } }
        expect(receive(echo, outgoing_echo: true)).to be_nil
        expect(receive({ message: { mid: 'm1', text: 'Oi' } })).to include('source_id' => '987', 'headline' => 'Promoção')

        inbox.conversations.last.resolved!
        expect(receive({ message: { mid: 'm2', text: 'Outro dia' } })).to be_nil
      end
    end

    context 'when message is a postback' do
      let(:postback_message_object) do
        {
          messaging: {
            sender: { id: '3383290475046708' },
            recipient: { id: facebook_channel.page_id },
            timestamp: 1_772_452_164_516,
            postback: {
              title: 'Get Started',
              payload: 'GET_STARTED_PAYLOAD'
            }
          }
        }.to_json
      end
      let(:postback_message) { Integrations::Facebook::MessageParser.new(postback_message_object) }

      before do
        allow(Koala::Facebook::API).to receive(:new).and_return(fb_object)
        allow(fb_object).to receive(:get_object).and_return(
          { first_name: 'Jane', last_name: 'Dae', profile_pic: 'https://chatwoot-assets.local/sample.png' }.with_indifferent_access
        )
      end

      it 'creates an incoming message using the postback title' do
        described_class.new(postback_message, facebook_channel.inbox).perform

        message = facebook_channel.inbox.messages.last
        expect(message).to be_present
        expect(message.content).to eq('Get Started')
      end

      it 'marks only the taps on the menu and questions we put on the page' do
        described_class.new(postback_message, facebook_channel.inbox).perform
        ours = postback_message_object.sub('GET_STARTED_PAYLOAD', Facebook::MessengerProfile::TAP)
        described_class.new(Integrations::Facebook::MessageParser.new(ours), facebook_channel.inbox).perform

        expect(facebook_channel.inbox.messages.order(:id).map { |message| message.content_attributes['profile_tap'] }).to eq([nil, true])
      end
    end

    context 'when lock to single conversation' do
      subject(:mocked_message_builder) do
        described_class.new(mocked_incoming_fb_text_message, facebook_channel.inbox).perform
      end

      let!(:mocked_message_object) { build(:mocked_message_text, sender_id: contact_inbox.source_id).to_json }
      let!(:mocked_incoming_fb_text_message) { Integrations::Facebook::MessageParser.new(mocked_message_object) }
      let(:contact) { create(:contact, name: 'Jane Dae') }
      let(:contact_inbox) { create(:contact_inbox, contact_id: contact.id, inbox_id: facebook_channel.inbox.id) }

      context 'when lock to single conversation is disabled' do
        before do
          facebook_channel.inbox.update!(lock_to_single_conversation: false)
          stub_request(:get, /graph.facebook.com/)
        end

        it 'creates a new conversation if existing conversation is not present' do
          inital_count = Conversation.count

          mocked_message_builder

          facebook_channel.inbox.reload

          expect(facebook_channel.inbox.conversations.count).to eq(1)
          expect(Conversation.count).to eq(inital_count + 1)
        end

        it 'will not create a new conversation if last conversation is not resolved' do
          existing_conversation = create(:conversation, account_id: facebook_channel.inbox.account.id, inbox_id: facebook_channel.inbox.id,
                                                        contact_id: contact.id, contact_inbox_id: contact_inbox.id,
                                                        status: :open)

          mocked_message_builder

          facebook_channel.inbox.reload

          expect(facebook_channel.inbox.conversations.last.id).to eq(existing_conversation.id)
        end

        it 'creates a new conversation if last conversation is resolved' do
          existing_conversation = create(:conversation, account_id: facebook_channel.inbox.account.id, inbox_id: facebook_channel.inbox.id,
                                                        contact_id: contact.id, contact_inbox_id: contact_inbox.id, status: :resolved)

          inital_count = Conversation.count

          mocked_message_builder

          facebook_channel.inbox.reload

          expect(facebook_channel.inbox.conversations.last.id).not_to eq(existing_conversation.id)
          expect(Conversation.count).to eq(inital_count + 1)
        end
      end

      context 'when lock to single conversation is enabled' do
        before do
          facebook_channel.inbox.update!(lock_to_single_conversation: true)
          stub_request(:get, /graph.facebook.com/)
        end

        it 'creates a new conversation if existing conversation is not present' do
          inital_count = Conversation.count
          mocked_message_builder

          facebook_channel.inbox.reload

          expect(facebook_channel.inbox.conversations.count).to eq(1)
          expect(Conversation.count).to eq(inital_count + 1)
        end

        it 'reopens last conversation if last conversation exists' do
          existing_conversation = create(:conversation, account_id: facebook_channel.inbox.account.id, inbox_id: facebook_channel.inbox.id,
                                                        contact_id: contact.id, contact_inbox_id: contact_inbox.id)

          inital_count = Conversation.count

          mocked_message_builder

          facebook_channel.inbox.reload

          expect(facebook_channel.inbox.conversations.last.id).to eq(existing_conversation.id)
          expect(Conversation.count).to eq(inital_count)
        end
      end
    end
  end
end

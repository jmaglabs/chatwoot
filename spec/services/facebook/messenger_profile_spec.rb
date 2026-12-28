require 'rails_helper'

RSpec.describe Facebook::MessengerProfile do
  subject(:profile) { described_class.new(channel) }

  let(:url) { 'https://graph.facebook.com/v18.0/me/messenger_profile' }
  let(:channel) do
    stub_request(:post, %r{graph.facebook.com/.*/subscribed_apps})
    create(:channel_facebook_page)
  end
  let(:wanted) do
    { enabled: true, greeting: ' Oi! ', questions: ['Qual o  horário?', ' '],
      menu: [{ title: 'Ver planos', url: '' }, { title: 'Site', url: 'https://loja.example.com' }, { title: '', url: '' }] }
  end

  before do
    stub_request(:post, url).to_return_json(body: { result: 'success' })
    stub_request(:delete, url).to_return_json(body: { result: 'success' })
  end

  it 'starts off and empty, and saves a draft without calling Meta' do
    expect(profile.settings).to eq(enabled: false, greeting: '', questions: [], menu: [])

    profile.update(wanted.merge(enabled: false))

    expect(profile.settings).to include(enabled: false, greeting: 'Oi!', questions: ['Qual o horário?'])
    expect(a_request(:any, url)).not_to have_been_made
  end

  it 'puts the greeting, the start button, the questions and the menu on the page' do
    tap = { payload: described_class::TAP }
    profile.update(wanted)

    expect(a_request(:post, url).with(
             headers: { 'Authorization' => "Bearer #{channel.page_access_token}" },
             body: {
               get_started: tap,
               greeting: [{ locale: 'default', text: 'Oi!' }],
               ice_breakers: [{ locale: 'default', call_to_actions: [{ question: 'Qual o horário?', **tap }] }],
               persistent_menu: [{ locale: 'default', composer_input_disabled: false,
                                   call_to_actions: [{ type: 'postback', title: 'Ver planos', **tap },
                                                     { type: 'web_url', title: 'Site', url: 'https://loja.example.com' }] }]
             }
           )).to have_been_made.once
    expect(a_request(:delete, url)).not_to have_been_made
    expect(channel.reload.messenger_profile).to include('enabled' => true, 'questions' => ['Qual o horário?'])
  end

  it 'takes it off the page when Meta may have put it there without answering' do
    stub_request(:post, url).to_timeout
    expect { profile.update(wanted) }.to raise_error(Instagram::GraphClient::Error)
    expect(profile.settings).to include(enabled: false)

    stub_request(:post, url).to_return_json(body: { result: 'success' })
    allow(Facebook::Messenger::Subscriptions).to receive(:unsubscribe)
    channel.reload.destroy!
    expect(a_request(:delete, url).with(body: { fields: described_class::FIELDS })).to have_been_made.once
  end

  it 'takes off the page what was left blank' do
    profile.update(wanted.merge(greeting: '', questions: []))

    expect(a_request(:delete, url).with(body: { fields: %w[ice_breakers greeting] })).to have_been_made.once
    expect(a_request(:post, url).with { |request| request.body.exclude?('greeting') && request.body.include?('persistent_menu') }).to have_been_made
  end

  it 'takes everything off the page when it is turned off, and keeps the texts' do
    profile.update(wanted)
    profile.update(wanted.merge(enabled: false))

    expect(a_request(:delete, url).with(body: { fields: described_class::FIELDS })).to have_been_made.once
    expect(profile.settings).to include(enabled: false, greeting: 'Oi!')
  end

  it 'keeps what was saved when Meta refuses' do
    stub_request(:post, url).to_return_json(status: 400, body: { error: { code: 100, message: 'no' } })

    expect { profile.update(wanted) }.to raise_error(Instagram::GraphClient::Error)
    expect(channel.reload.messenger_profile).to eq({})
  end

  {
    'a long greeting' => [{ greeting: 'a' * 161 }, '160'],
    'too many questions' => [{ questions: %w[a b c d e] }, '4'],
    'a long question' => [{ questions: ['a' * 81] }, '80'],
    'too many menu options' => [{ menu: Array.new(6) { { title: 'a' } } }, '5'],
    'a long menu option' => [{ menu: [{ title: 'a' * 31 }] }, '30'],
    'a menu link without a name' => [{ menu: [{ title: '', url: 'https://loja.example.com' }] }, '30'],
    'a bad link' => [{ menu: [{ title: 'Site', url: 'javascript:alert(1)' }] }, 'https://'],
    'a link that is not an address' => [{ menu: [{ title: 'Site', url: 'https://minha loja' }] }, 'https://']
  }.each do |name, (change, hint)|
    it "refuses #{name} before calling Meta" do
      expect { profile.update(wanted.merge(change)) }.to raise_error(described_class::Invalid, /#{Regexp.escape(hint)}/)
      expect(a_request(:any, url)).not_to have_been_made
    end
  end
end

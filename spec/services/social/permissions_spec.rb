require 'rails_helper'

RSpec.describe Social::Permissions do
  let(:channel) do
    stub_request(:post, %r{graph.facebook.com/.*/subscribed_apps}).to_return_json(body: { success: true })
    create(:channel_facebook_page, page_id: 'page-1')
  end
  let(:permissions) { described_class.new(channel.inbox) }

  before do
    channel
    allow(GlobalConfigService).to receive(:load).and_call_original
    allow(GlobalConfigService).to receive(:load).with('FB_APP_ID', '').and_return('app')
    allow(GlobalConfigService).to receive(:load).with('FB_APP_SECRET', '').and_return('secret')
  end

  def answer(body)
    stub_request(:get, %r{graph.facebook.com/.*/debug_token}).with(query: { input_token: channel.page_access_token },
                                                                   headers: { 'Authorization' => 'Bearer app|secret' }).to_return_json(body: body)
  end

  it 'knows whether the login lets us post' do
    answer(data: { scopes: %w[pages_manage_posts pages_read_engagement pages_messaging] })
    expect(permissions).to be_granted
    answer(data: { scopes: %w[pages_read_engagement] })
    expect(permissions).not_to be_granted
  end

  it 'knows whether the login lets us take care of the comments' do
    answer(data: { scopes: %w[pages_read_user_content pages_manage_engagement] })
    expect(permissions.granted?(:comment)).to be(true)
    expect(permissions.granted?).to be(false)
    answer(data: { scopes: %w[pages_read_user_content pages_manage_posts pages_read_engagement] })
    expect(permissions.granted?(:comment)).to be(false)
  end

  it 'does not guess when Meta does not say' do
    answer(error: { code: 100 })
    expect(permissions.granted?).to be_nil
    stub_request(:get, /debug_token/).to_timeout
    expect(permissions.granted?).to be_nil
    allow(GlobalConfigService).to receive(:load).with('FB_APP_SECRET', '').and_return('')
    expect(permissions.granted?).to be_nil
  end
end

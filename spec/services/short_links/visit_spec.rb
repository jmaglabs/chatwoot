require 'rails_helper'

RSpec.describe ShortLinks::Visit do
  let(:phone) do
    'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1'
  end
  let(:android) { 'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36' }
  let(:tablet) { 'Mozilla/5.0 (iPad; CPU OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1' }
  let(:computer) { 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36' }
  let(:mac) { 'Mozilla/5.0 (Macintosh; Intel Mac OS X 14_5) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Safari/605.1.15' }
  let(:in_app) { "#{android} Instagram 320.0.0.42.101 Android" }

  around { |example| with_modified_env(SHORT_LINKS_DOMAIN: 'go.example.com') { example.run } }

  def visit(agent: phone, verb: 'GET', path: '/short-links-gate/promo', **headers)
    env = Rack::MockRequest.env_for("https://go.example.com#{path}", method: verb)
    env['HTTP_USER_AGENT'] = agent if agent
    described_class.new(ActionDispatch::Request.new(env.merge(headers)))
  end

  it 'counts a person opening the link in a browser or inside an app' do
    [phone, android, tablet, computer, mac, in_app].each { |agent| expect(visit(agent: agent).counts?).to be(true), agent }
  end

  it 'does not count the previews of chat apps and social networks, robots and tools' do
    ['WhatsApp/2.23.20.0 A', 'facebookexternalhit/1.1 (+http://www.facebook.com/externalhit_uatext.php)', 'TelegramBot (like TwitterBot)',
     'Slackbot-LinkExpanding 1.0 (+https://api.slack.com/robots)', 'Mozilla/5.0 (compatible; Discordbot/2.0; +https://discordapp.com)',
     'Twitterbot/1.0', 'LinkedInBot/1.0 (compatible; Mozilla/5.0; Apache-HttpClient +http://www.linkedin.com)',
     'Mozilla/5.0 (compatible; Googlebot/2.1; +http://www.google.com/bot.html)', 'Mozilla/5.0 (compatible; bingbot/2.0; +http://www.bing.com/bingbot.htm)',
     'curl/8.5.0', 'Wget/1.21', 'python-requests/2.32.0', 'Go-http-client/2.0', 'okhttp/4.12.0', 'axios/1.7.2', 'PostmanRuntime/7.39.0',
     "#{computer} HeadlessChrome/126.0.0.0", 'Mozilla/5.0 (X11; Linux x86_64) Chrome-Lighthouse'].each do |agent|
      expect(visit(agent: agent).counts?).to be(false), agent
    end
  end

  it 'does not count a request without a browser name, a HEAD, nor a page loaded ahead' do
    expect(visit(agent: nil).counts?).to be(false)
    expect(visit(agent: '').counts?).to be(false)
    expect(visit(verb: 'HEAD').counts?).to be(false)
    [%w[HTTP_SEC_PURPOSE prefetch], %w[HTTP_SEC_PURPOSE prefetch;prerender], %w[HTTP_PURPOSE prefetch], %w[HTTP_X_PURPOSE preview],
     %w[HTTP_X_MOZ prefetch]].each do |name, value|
      expect(visit(name => value).counts?).to be(false), "#{name}: #{value}"
    end
  end

  it 'does not count a browser name too long to be read, which is nothing to warn about' do
    allow(Rails.logger).to receive(:warn)
    limit = Browser.user_agent_size_limit
    too_long = computer.ljust(limit, ' x')

    expect(visit(agent: computer.ljust(limit - 1, ' x')).counts?).to be(true)
    expect(visit(agent: too_long).counts?).to be(false)
    expect(visit(agent: "#{computer} #{'x' * 3_000}").counts?).to be(false)
    # The size is the one in bytes: this one has fewer characters than the limit.
    expect(visit(agent: "#{computer} #{'é' * 1_000}").counts?).to be(false)
    expect(visit(agent: too_long).device).to eq('other')
    expect(Rails.logger).not_to have_received(:warn)
  end

  it 'does not count what it fails to read, instead of failing with it' do
    allow(Rails.logger).to receive(:warn)
    allow(Browser).to receive(:new).and_raise(Browser::Error, 'unread')

    expect(visit.counts?).to be(false)
    expect(Rails.logger).to have_received(:warn).with('Short link visit not read (Browser::Error)')
  end

  it 'tells the kind of device' do
    expect([phone, android, in_app].map { |agent| visit(agent: agent).device }).to all(eq('mobile'))
    expect(visit(agent: tablet).device).to eq('tablet')
    linux = 'Mozilla/5.0 (X11; Linux x86_64; rv:127.0) Gecko/20100101 Firefox/127.0'
    expect([computer, mac, linux].map { |agent| visit(agent: agent).device }).to all(eq('desktop'))
    expect(visit(agent: 'SomethingNew/1.0').device).to eq('other')
    expect(ShortLinkClick::DEVICES).to include(visit(agent: 'x' * 300).device)
  end

  it 'tells the site the opening came from, and only the site' do
    {
      'https://www.social.example/some/post?id=1' => 'social.example',
      'http://Blog.Example.org:8080/a' => 'blog.example.org',
      'android-app://com.example.app/' => 'com.example.app',
      'https://go.example.com/other' => nil,
      'not an address' => nil,
      "https://#{'a' * 101}.example/" => nil,
      '' => nil
    }.each do |referer, host|
      expect(visit('HTTP_REFERER' => referer).referrer_host).to eq(host), referer
    end
    expect(visit.referrer_host).to be_nil
  end

  it 'reads the click ids of the ad platforms from the address, and nothing else' do
    found = visit(path: '/short-links-gate/promo?gclid=abc&fbclid=def&next=https%3A%2F%2Fevil.example&utm_source=x').click_ids

    expect(found).to eq('gclid' => 'abc', 'fbclid' => 'def')
  end
end

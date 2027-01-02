require 'rails_helper'

RSpec.describe ShortLinks::HostGate do
  let(:seen) { [] }
  let(:app) do
    lambda do |env|
      seen << env
      [200, { 'content-type' => 'text/plain' }, ['the product']]
    end
  end
  let(:gate) { described_class.new(app) }

  around { |example| with_modified_env(SHORT_LINKS_DOMAIN: 'go.example.com') { example.run } }

  # `query` as it arrives, also what no address of a test could carry; `headers` as the server gives them.
  def call(path, host: 'go.example.com', verb: 'GET', query: nil, headers: {})
    env = Rack::MockRequest.env_for("http://#{host}#{path}", method: verb).merge('HTTP_HOST' => host).merge(headers)
    env['QUERY_STRING'] = query if query
    status, response_headers, body = gate.call(env)
    [status, response_headers, body.to_a.join]
  end

  def inner_paths
    seen.map { |env| env['PATH_INFO'] }
  end

  # What a proxy in front of the product tells about the address that was typed.
  def told(host)
    { 'HTTP_X_FORWARDED_HOST' => host }
  end

  it 'lets every other address through untouched' do
    status, _headers, body = call('/app/login', host: 'app.example.com', query: 'next=/a b&off=10%',
                                                headers: { 'HTTP_ACCEPT' => 'text/html', 'CONTENT_TYPE' => 'text/plain' })

    expect([status, body]).to eq([200, 'the product'])
    expect(seen.first).to include('PATH_INFO' => '/app/login', 'QUERY_STRING' => 'next=/a b&off=10%', 'HTTP_ACCEPT' => 'text/html',
                                  'CONTENT_TYPE' => 'text/plain')
    expect(seen.first).not_to have_key(described_class::FLAG)
  end

  it 'is not there without an address for the links' do
    with_modified_env(SHORT_LINKS_DOMAIN: nil) do
      expect(call('/app/login').first).to eq(200)
      expect(seen.first).not_to have_key(described_class::FLAG)
    end
  end

  it 'takes a link to the inner path, in small letters, with the plain pairs that came after the question mark' do
    call('/Promo-2027?gclid=abc&x=1')

    expect(seen.first).to include(
      'PATH_INFO' => '/short-links-gate/promo-2027', 'QUERY_STRING' => 'gclid=abc&x=1', 'SCRIPT_NAME' => '',
      'REQUEST_URI' => '/short-links-gate/promo-2027?gclid=abc&x=1', 'ORIGINAL_FULLPATH' => '/short-links-gate/promo-2027?gclid=abc&x=1',
      described_class::FLAG => true
    )
  end

  it 'leaves at the door what is not a plain pair, so that nothing there stops a link' do
    {
      'off=10%' => '',
      'gclid=Cj0_abc-1.2~x&off=10%&fbclid=IwAR0' => 'gclid=Cj0_abc-1.2~x&fbclid=IwAR0',
      'a=%E7%E3o&b=%zz&c=1' => 'c=1',
      "a=\xE7\xE3o&gclid=abc".b => 'gclid=abc',
      'a=1&a[b]=2&a[]=3' => 'a=1',
      'next=https://evil.example&=x&y=&z&&ok=1' => 'ok=1',
      "#{'k' * 33}=1&k=#{'v' * 513}&ok=#{'v' * 512}" => "ok=#{'v' * 512}",
      Array.new(25) { |index| "p#{index}=1" }.join('&') => Array.new(20) { |index| "p#{index}=1" }.join('&')
    }.each do |query, passed|
      seen.clear
      call('/promo', query: query)

      full = passed.empty? ? '/short-links-gate/promo' : "/short-links-gate/promo?#{passed}"
      expect(seen.first).to include('QUERY_STRING' => passed, 'REQUEST_URI' => full, 'ORIGINAL_FULLPATH' => full), query
    end
  end

  it 'does not read the kind of answer that was asked for, nor what was sent along' do
    call('/promo', headers: { 'HTTP_ACCEPT' => 'anything', 'CONTENT_TYPE' => 'application/json', 'HTTP_USER_AGENT' => 'A browser',
                              'HTTP_REFERER' => 'https://social.example/p/1', 'HTTP_ACCEPT_LANGUAGE' => 'pt-BR' })

    expect(seen.first).not_to include('HTTP_ACCEPT', 'CONTENT_TYPE')
    expect(seen.first).to include('HTTP_USER_AGENT' => 'A browser', 'HTTP_REFERER' => 'https://social.example/p/1',
                                  'HTTP_ACCEPT_LANGUAGE' => 'pt-BR')
  end

  it 'takes the bare address and a link with a bar at the end' do
    call('/')
    call('')
    call('/promo/')
    call('/a_b-9', verb: 'HEAD')

    expect(inner_paths).to eq(%w[/short-links-gate /short-links-gate /short-links-gate/promo /short-links-gate/a_b-9])
  end

  it 'serves nothing else of the product there' do
    ['/app/login', '/app/accounts/1/dashboard', '/api/v1/profile', '/auth/sign_in', '/super_admin/sign_in', '/vite/assets/app.js',
     '/packs/js/sdk.js', '/favicon.ico', '/404.html', '/manifest.json', '/short-links-gate/promo', '/widget.js',
     '/hc/help', "/#{'a' * 65}", '/promo/extra', '/promo%2Fextra', '/pro%20mo', '/.env', '//promo'].each do |path|
      status, headers, body = call(path)

      expect([status, body]).to eq([404, "Not found\n"]), path
      expect(headers).to include('cache-control' => 'no-store', 'x-robots-tag' => 'noindex, nofollow'), path
    end
    expect(seen).to be_empty
  end

  it 'only reads: nothing is sent to that address' do
    %w[POST PUT PATCH DELETE OPTIONS].each do |verb|
      expect(call('/promo', verb: verb).first).to eq(404), verb
      expect(call('/auth/sign_in', verb: verb).first).to eq(404), verb
    end
    expect(seen).to be_empty
  end

  it 'answers a HEAD without a body' do
    status, headers, body = call('/app/login', verb: 'HEAD')

    expect([status, body]).to eq([404, ''])
    expect(headers['content-length']).to eq('10')
  end

  it 'lets the previews of other apps read the links' do
    status, headers, body = call('/robots.txt')

    expect([status, body]).to eq([200, "User-agent: *\nDisallow:\n"])
    expect(headers['x-robots-tag']).to eq('noindex, nofollow')
    expect(seen).to be_empty
  end

  it 'knows the address in any case, with a port, and when a proxy tells it' do
    expect(call('/app/login', host: 'GO.Example.com:443').first).to eq(404)
    expect(call('/app/login', host: 'internal:3000', headers: told('go.example.com')).first).to eq(404)
    expect(call('/app/login', host: 'internal:3000', headers: told('edge.example.net, go.example.com')).first).to eq(404)
    expect(seen).to be_empty
  end

  it 'gains nothing for who makes up the header on the address of the panel' do
    status, = call('/app/login', host: 'app.example.com', headers: told('go.example.com'))

    expect(status).to eq(404)
    expect(seen).to be_empty
  end

  it 'sits before the files, the sessions and the routes of the product' do
    stack = Rails.application.middleware.map(&:klass)

    expect(stack.index(described_class)).to be < stack.index(ActionDispatch::Static)
    expect(stack.index(described_class)).to be < stack.index(ActionDispatch::Session::CookieStore)
    expect(stack.index(described_class)).to be < stack.index(Rack::Attack)
    expect(stack[stack.index(described_class) + 1]).to eq(Rack::Sendfile)
  end
end

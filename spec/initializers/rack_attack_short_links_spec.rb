require 'rails_helper'

# rubocop:disable RSpec/DescribeClass
describe 'Rack::Attack short link throttles' do
  let(:ip) { '203.0.113.7' }
  let(:creation) { '/api/v1/accounts/:account_id/short_links POST' }

  def throttle_key(name, path, method: 'GET', **more)
    env = {
      'REQUEST_METHOD' => method, 'PATH_INFO' => path, 'SCRIPT_NAME' => '', 'QUERY_STRING' => '', 'REMOTE_ADDR' => ip,
      'rack.input' => StringIO.new(''), 'rack.url_scheme' => 'https', 'action_dispatch.remote_ip' => ip
    }.merge(more)
    Rack::Attack.throttles.fetch(name).block.call(Rack::Attack::Request.new(env))
  end

  it 'counts by ip what arrives at the address of the links' do
    expect(throttle_key('short_links/ip', '/short-links-gate/promo', ShortLinks::HostGate::FLAG => true)).to eq(ip)
    expect(throttle_key('short_links/ip', '/short-links-gate', ShortLinks::HostGate::FLAG => true)).to eq(ip)
  end

  it 'leaves the rest of the product out of that count' do
    expect(throttle_key('short_links/ip', '/short-links-gate/promo')).to be_nil
    expect(throttle_key('short_links/ip', '/app/login')).to be_nil
  end

  it 'counts the creation of links by account' do
    expect(throttle_key(creation, '/api/v1/accounts/42/short_links', method: 'POST')).to eq(42)
    expect(throttle_key(creation, '/api/v1/accounts/42/short_links/', method: 'POST')).to eq(42)
    expect(throttle_key(creation, '/api/v1/accounts/42/short_links.json', method: 'POST')).to eq(42)
  end

  it 'counts as the same account every way of writing its address that the routes read as that account' do
    ['/api/v1/accounts/042/short_links', '/api/v1/accounts/%34%32/short_links', '/api/v1/accounts/42abc/short_links',
     '/api/v1/accounts/%2042/short_links', '/api/v1/accounts/+42/short_links', '/api/v1/accounts/42%2Fx/short_links',
     '/api/v1/accounts/42%00/short_links', '/api/v1/accounts/42;x/short_links', '//api/v1//accounts/42//short_links',
     '/api/v1/accounts/42/short_links//', '/api/v1/accounts/42/short_links.anything'].each do |path|
      expect(throttle_key(creation, path, method: 'POST')).to eq(42), path
    end
  end

  it 'does not count reading, changing nor other paths' do
    expect(throttle_key(creation, '/api/v1/accounts/42/short_links')).to be_nil
    expect(throttle_key(creation, '/api/v1/accounts/42/short_links/7', method: 'PATCH')).to be_nil
    expect(throttle_key(creation, '/api/v1/accounts/42/short_links/report', method: 'POST')).to be_nil
    expect(throttle_key(creation, '/api/v1/accounts/42/contacts', method: 'POST')).to be_nil
  end

  it 'has wide limits, that the installation can change' do
    expect(Rack::Attack.throttles.fetch('short_links/ip')).to have_attributes(limit: 300, period: 60)
    expect(Rack::Attack.throttles.fetch(creation)).to have_attributes(limit: 300, period: 3600)
    expect(Rails.root.join('config/initializers/rack_attack.rb').read).to include('RATE_LIMIT_SHORT_LINKS_IP', 'RATE_LIMIT_SHORT_LINK_CREATE')
  end
end
# rubocop:enable RSpec/DescribeClass

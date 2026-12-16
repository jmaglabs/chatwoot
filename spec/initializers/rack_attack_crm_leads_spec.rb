require 'rails_helper'

# rubocop:disable RSpec/DescribeClass
describe 'Rack::Attack lead source throttles' do
  let(:ip) { '203.0.113.7' }
  let(:token) { 'abcdefghijklmnopqrstuvwxyz123456' }

  def throttle_key(name, path, method: 'POST')
    env = {
      'REQUEST_METHOD' => method, 'PATH_INFO' => path, 'SCRIPT_NAME' => '', 'QUERY_STRING' => '',
      'CONTENT_TYPE' => 'application/json', 'CONTENT_LENGTH' => '2', 'REMOTE_ADDR' => ip,
      'rack.input' => StringIO.new('{}'), 'rack.url_scheme' => 'http', 'action_dispatch.remote_ip' => ip
    }
    Rack::Attack.throttles.fetch(name).block.call(Rack::Attack::Request.new(env))
  end

  it 'counts lead posts by ip' do
    expect(throttle_key('crm/leads/ip', "/crm/leads/#{token}")).to eq(ip)
  end

  it 'counts lead posts by a hash of the token' do
    key = throttle_key('crm/leads/token', "/crm/leads/#{token}")

    expect(key).to eq(Digest::SHA256.hexdigest(token))
    expect(key).not_to include(token)
  end

  it 'ignores other paths and methods' do
    expect(throttle_key('crm/leads/ip', '/api/v1/accounts/1/crm/lead_sources')).to be_nil
    expect(throttle_key('crm/leads/token', "/crm/leads/#{token}", method: 'GET')).to be_nil
  end
end
# rubocop:enable RSpec/DescribeClass

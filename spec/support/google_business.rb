# Simulated Google login and Business Profile APIs: no real call is made in the specs.
module GoogleBusinessHelpers
  ACCOUNTS = 'https://mybusinessaccountmanagement.googleapis.com/v1/accounts'.freeze
  LOCATIONS = 'https://mybusinessbusinessinformation.googleapis.com/v1'.freeze

  # { 'accounts/1' => [google_location('10'), ...] }
  def stub_google_business(groups)
    accounts = groups.keys.map { |name| { name: name, accountName: "Grupo #{name}", type: 'LOCATION_GROUP' } }
    stub_request(:get, ACCOUNTS).with(query: hash_including({})).to_return(body: { accounts: accounts }.to_json)
    groups.each do |name, locations|
      stub_request(:get, "#{LOCATIONS}/#{name}/locations").with(query: hash_including({})).to_return(body: { locations: locations }.to_json)
    end
  end

  def google_location(id, title: "Loja #{id}", **)
    { name: "locations/#{id}", title: title, metadata: { hasVoiceOfMerchant: true }, ** }
  end

  def google_business_refusal(status: 'PERMISSION_DENIED', reason: nil, **metadata)
    details = reason ? [{ '@type': 'type.googleapis.com/google.rpc.ErrorInfo', reason: reason, domain: 'googleapis.com', metadata: metadata }] : []
    { error: { code: 403, status: status, message: 'Texto do Google', details: details } }.to_json
  end
end

RSpec.configure { |config| config.include GoogleBusinessHelpers, :google_business }

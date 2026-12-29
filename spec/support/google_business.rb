# Simulated Google login and Business Profile APIs: no real call is made in the specs.
module GoogleBusinessHelpers
  ACCOUNTS = 'https://mybusinessaccountmanagement.googleapis.com/v1/accounts'.freeze
  LOCATIONS = 'https://mybusinessbusinessinformation.googleapis.com/v1'.freeze

  REVIEWS = 'https://mybusiness.googleapis.com/v4'.freeze

  # { 'accounts/1' => [google_location('10'), ...] }. owner: the Google account that entered, which has no profile of its own.
  def stub_google_business(listed = {}, owner: nil, **more)
    groups = listed.merge(more)
    accounts = groups.keys.map { |name| { name: name, accountName: "Grupo #{name}", type: 'LOCATION_GROUP' } }
    if owner
      accounts.unshift({ name: owner, accountName: "Pessoa #{owner}", type: 'PERSONAL' })
      groups = { owner => [], **groups }
    end
    stub_request(:get, ACCOUNTS).with(query: hash_including({})).to_return(body: { accounts: accounts }.to_json)
    groups.each do |name, locations|
      stub_request(:get, "#{LOCATIONS}/#{name}/locations").with(query: hash_including({})).to_return(body: { locations: locations }.to_json)
    end
  end

  def google_location(id, title: "Loja #{id}", **)
    { name: "locations/#{id}", title: title, metadata: { hasVoiceOfMerchant: true }, ** }
  end

  def google_review(id, stars: 'FIVE', at: 1.hour.ago, reply: nil, **)
    { reviewId: id, reviewer: { displayName: 'Pessoa Fictícia', profilePhotoUrl: 'https://example.com/a.png' }, starRating: stars,
      comment: "Texto #{id}", createTime: at.utc.iso8601, updateTime: at.utc.iso8601, reviewReply: reply, ** }.compact
  end

  # One page of reviews of accounts/1/locations/<location>.
  def stub_google_reviews(location, reviews, page_token: nil, next_page: nil, **totals)
    query = { pageSize: 50, orderBy: 'updateTime desc', pageToken: page_token }.compact
    stub_request(:get, "#{REVIEWS}/accounts/1/#{location}/reviews").with(query: query).to_return(
      body: { reviews: reviews, averageRating: 4.5, totalReviewCount: reviews.size, nextPageToken: next_page, **totals }.compact.to_json
    )
  end

  def google_business_refusal(status: 'PERMISSION_DENIED', reason: nil, **metadata)
    details = reason ? [{ '@type': 'type.googleapis.com/google.rpc.ErrorInfo', reason: reason, domain: 'googleapis.com', metadata: metadata }] : []
    { error: { code: 403, status: status, message: 'Texto do Google', details: details } }.to_json
  end
end

RSpec.configure { |config| config.include GoogleBusinessHelpers, :google_business }

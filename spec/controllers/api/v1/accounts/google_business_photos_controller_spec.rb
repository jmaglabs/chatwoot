require 'rails_helper'

RSpec.describe 'Google Business photos API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:connection) { create(:google_business_connection, :connected, account: account) }
  let(:profile) { create(:google_business_profile, google_business_connection: connection) }
  let(:url) { "/api/v1/accounts/#{account.id}/google_business_profiles/#{profile.id}/photos" }
  let(:google) { "https://mybusiness.googleapis.com/v4/#{profile.google_path}/media" }
  let(:file) { create(:social_media_file, account: account, width: 400, height: 300) }

  before { stub_request(:post, 'https://oauth2.googleapis.com/token').to_return_json(body: { access_token: 'token' }) }

  def headers(user = admin)
    user.create_new_auth_token
  end

  def add(category: 'interior', file_id: file.id)
    post url, params: { file_id: file_id, category: category }, headers: headers, as: :json
    response.parsed_body['code'] if response.body.present?
  end

  it 'shows the photos of the profile, a page at a time' do
    media = [{ name: "#{profile.google_path}/media/AF1", mediaFormat: 'PHOTO', locationAssociation: { category: 'INTERIOR' },
               googleUrl: 'https://lh3.example.com/a', thumbnailUrl: 'https://lh3.example.com/a-small',
               createTime: '2026-12-01T10:00:00Z', insights: { viewCount: '31' } },
             { name: "#{profile.google_path}/media/AF2", mediaFormat: 'VIDEO', locationAssociation: { category: 'LOGO' },
               googleUrl: 'javascript:alert(1)', createTime: '1970-01-01T00:00:00Z' }]
    stub_request(:get, google).with(query: { pageSize: 24, pageToken: 'more' })
                              .to_return_json(body: { mediaItems: media, totalMediaItemCount: 30, nextPageToken: 'next' })
    get url, params: { page_token: 'more' }, headers: headers

    expect(response.parsed_body['meta']).to eq('total' => 30, 'next_page_token' => 'next')
    expect(response.parsed_body['payload']).to eq(
      [{ 'id' => 'AF1', 'url' => 'https://lh3.example.com/a', 'thumbnail_url' => 'https://lh3.example.com/a-small', 'video' => false,
         'category' => 'interior', 'created_at' => Time.utc(2026, 12, 1, 10).to_i, 'views' => 31 },
       { 'id' => 'AF2', 'url' => nil, 'thumbnail_url' => nil, 'video' => true, 'category' => 'profile', 'created_at' => nil, 'views' => nil }]
    )
  end

  it 'sends a photo of the library, and tells it in the activity log' do
    request = stub_request(:post, google).with do |sent|
      body = JSON.parse(sent.body)
      body.slice('mediaFormat', 'locationAssociation') == { 'mediaFormat' => 'PHOTO', 'locationAssociation' => { 'category' => 'INTERIOR' } } &&
        body['sourceUrl'].start_with?('http')
    end.to_return_json(body: {})

    expect { expect(add).to be_nil }.to change { Audited::Audit.where(auditable: profile).count }.by(1)
    expect(response).to have_http_status(:no_content)
    expect(request).to have_been_requested.once
    expect(Audited::Audit.last.audited_changes).to eq('record_name' => profile.title, 'fields' => ['photos'])
  end

  it 'sends nothing that Google would refuse' do
    expect(add(category: 'other')).to eq('photo_category')
    file.update!(width: 249)
    expect(add).to eq('photo_small')
    # It would go with 205x2048.
    file.update!(width: 300, height: 3000)
    expect(add).to eq('photo_long')
    expect(add(file_id: create(:social_media_file, account: account, kind: 'video').id)).to eq('photo_only')
    add(file_id: create(:social_media_file).id)
    expect(response).to have_http_status(:not_found)
    expect(a_request(:post, google)).not_to have_been_made

    # The cover and the photo of the profile have no smallest size.
    stub_request(:post, google).to_return_json(body: {})
    expect(add(category: 'cover')).to be_nil
  end

  it 'takes a photo out, and says when it was not there' do
    request = stub_request(:delete, "#{google}/AF1").to_return_json(body: {})
    delete "#{url}/AF1", headers: headers
    expect(response).to have_http_status(:no_content)
    expect(request).to have_been_requested.once

    stub_request(:delete, "#{google}/AF2").to_return_json(status: 404, body: { error: { status: 'NOT_FOUND' } })
    delete "#{url}/AF2", headers: headers
    expect(response.parsed_body['code']).to eq('photo_gone')
  end

  it 'deletes nothing but a photo' do
    request = stub_request(:delete, /mybusiness/).to_return_json(body: {})
    ['%2E%2E', '%2E', '%2E%2E%2Freviews', 'AF1%2F%2E%2E'].each do |id|
      delete "#{url}/#{id}", headers: headers
      expect(response).not_to be_successful
    end
    expect(request).not_to have_been_requested
    expect(Audited::Audit.where(auditable: profile)).to be_empty
  end

  it 'says when the storage did not give the photo, and sends nothing' do
    media_url = instance_double(Social::Publishing::MediaUrl)
    allow(media_url).to receive(:perform).and_raise(IOError)
    allow(Social::Publishing::MediaUrl).to receive(:new).and_return(media_url)

    expect(add).to eq('photo_unprepared')
    expect(a_request(:post, google)).not_to have_been_made
  end

  it 'tells a photo that Google did not confirm, and never sends it twice' do
    request = stub_request(:post, google).to_timeout
    expect { expect(add).to eq('photo_unconfirmed') }.to change { Audited::Audit.where(auditable: profile).count }.by(1)
    expect(request).to have_been_requested.once
    expect(Audited::Audit.last.audited_changes).to include('fields' => ['photos'], 'confirmed' => false)

    stub_request(:delete, "#{google}/AF1").to_return(status: 500)
    delete "#{url}/AF1", headers: headers
    expect(response.parsed_body['code']).to eq('photo_unconfirmed')
    expect(Audited::Audit.last.audited_changes).to include('fields' => ['photos'], 'confirmed' => false)
  end

  it 'is only for administrators' do
    get url, headers: headers(create(:user, account: account, role: :agent))
    expect(response).to have_http_status(:unauthorized)
  end
end

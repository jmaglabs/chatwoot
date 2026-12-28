require 'rails_helper'

RSpec.describe 'Social collections API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:path) { "/api/v1/accounts/#{account.id}/social/collections" }

  def call(method, url = path, user: admin, **params)
    public_send(method, url, params: params, headers: user.create_new_auth_token)
  end

  def body
    response.parsed_body
  end

  it 'creates, renames and lists by name with how many files each one has' do
    create(:social_media_collection)
    call(:post, name: '  Verão   2027 ')
    expect(response).to have_http_status(:created)
    expect(body['payload']).to include('name' => 'Verão 2027', 'files_count' => 0)
    id = body['payload']['id']
    create(:social_media_collection, account: account, name: 'bastidores', files: create_list(:social_media_file, 2, account: account))

    call(:patch, "#{path}/#{id}", name: 'Verão')
    call(:get)

    expect(body['payload'].map { |item| item.values_at('name', 'files_count') }).to eq([['bastidores', 2], ['Verão', 0]])
  end

  it 'refuses an empty name and one that is already there' do
    create(:social_media_collection, account: account, name: 'Verão')

    [' ', 'verão', 'a' * 81].each do |name|
      call(:post, name: name)
      expect(response).to have_http_status(:unprocessable_entity)
      expect(body['message']).to start_with('Collection name')
    end
  end

  it 'refuses the second of two equal names sent at the same moment' do
    create(:social_media_collection, account: account, name: 'Verão')
    allow_any_instance_of(ActiveRecord::Validations::UniquenessValidator).to receive(:validate_each) # rubocop:disable RSpec/AnyInstance

    call(:post, name: 'Verão')

    expect(response).to have_http_status(:unprocessable_entity)
    expect(body['error']).to eq('There is already a collection with this name.')
  end

  it 'deletes the collection and keeps the files' do
    file = create(:social_media_file, account: account)
    collection = create(:social_media_collection, account: account, files: [file])

    call(:delete, "#{path}/#{create(:social_media_collection).id}")
    expect(response).to have_http_status(:not_found)

    call(:delete, "#{path}/#{collection.id}")
    expect(response).to have_http_status(:no_content)
    expect(file.reload.collections).to be_empty
  end

  it 'is not for who only answers' do
    call(:get, user: create(:user, account: account, role: :agent))

    expect(response).to have_http_status(:unauthorized)
  end
end

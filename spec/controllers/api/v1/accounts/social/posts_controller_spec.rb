require 'rails_helper'

RSpec.describe 'Social posts API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:channel) do
    create(:channel_instagram, account: account, auth_type: 'unified_login', instagram_id: 'ig-1', provider_name: 'minhaloja', expires_at: nil)
  end
  let(:inbox) { channel.inbox }
  let(:page) { create(:channel_facebook_page, account: account, page_id: 'page-1', inbox: create(:inbox, account: account)).inbox }
  let(:base) { "/api/v1/accounts/#{account.id}/social/posts" }

  before { stub_request(:post, %r{graph.facebook.com/.*/subscribed_apps}).to_return_json(body: { success: true }) }

  def call(method, url = base, user: admin, **params)
    public_send(method, url, params: params, headers: user.create_new_auth_token)
  end

  def body
    response.parsed_body
  end

  it 'lists the posts of both networks together, the newest first' do
    older = create(:instagram_post, inbox: inbox, posted_at: 2.days.ago)
    newer = create(:instagram_post, inbox: page, posted_at: 1.day.ago)
    create(:instagram_post, inbox: page, posted_at: nil)
    create(:instagram_post, inbox: create(:channel_instagram, auth_type: 'unified_login', instagram_id: 'ig-2').inbox)

    call(:get)

    expect(body['payload'].map { |post| post.values_at('id', 'network') }).to eq([[newer.id, 'facebook'], [older.id, 'instagram']])
    expect(body['meta']).to include('next_page' => nil, 'timezone' => 'America/Sao_Paulo')
    expect(body['meta']['inboxes']).to contain_exactly(include('id' => inbox.id, 'network' => 'instagram', 'username' => 'minhaloja'),
                                                       include('id' => page.id, 'network' => 'facebook', 'name' => 'Facebook'))

    call(:get, inbox_id: inbox.id)
    expect(body['payload'].pluck('id')).to eq([older.id])
  end

  describe 'the name of each network' do
    before { [inbox, page] }

    def names
      call(:get)
      body['meta']['inboxes'].to_h { |item| [item['id'], item.values_at('name', 'account', 'label')] }
    end

    it 'comes with the account behind it' do
      page.channel.update!(provider_name: 'Loja Azul')

      expect(names).to eq(inbox.id => [inbox.name, '@minhaloja', "#{inbox.name} (@minhaloja)"],
                          page.id => ['Facebook', 'Loja Azul', 'Facebook (Loja Azul)'])
    end

    it 'stays alone while the page has no name, and goes with the inbox when there are many pages' do
      expect(names[page.id]).to eq(['Facebook', nil, 'Facebook'])

      other = create(:channel_facebook_page, account: account, page_id: 'page-2', provider_name: 'Loja Verde',
                                             inbox: create(:inbox, account: account)).inbox
      expect(names).to include(page.id => ["Facebook (#{page.name})", nil, "Facebook (#{page.name})"],
                               other.id => ["Facebook (#{other.name})", 'Loja Verde', 'Facebook (Loja Verde)'])
    end
  end

  it 'goes page by page' do
    stub_const('Api::V1::Accounts::Social::PostsController::PER_PAGE', 2)
    create_list(:instagram_post, 3, inbox: inbox)

    call(:get)
    expect([body['payload'].size, body['meta']['next_page']]).to eq([2, 2])
    call(:get, page: 2)
    expect([body['payload'].size, body['meta']['next_page']]).to eq([1, nil])
  end

  it 'gives a month in the timezone of the account' do
    account.update!(reporting_timezone: 'Brasilia')
    november = create(:instagram_post, inbox: inbox, posted_at: Time.utc(2026, 12, 1, 2, 59))
    december = create(:instagram_post, inbox: inbox, posted_at: Time.utc(2027, 1, 1, 2, 59))

    call(:get, month: '2026-12')
    expect(body['payload'].pluck('id')).to eq([december.id])
    expect(body['meta']['timezone']).to eq('America/Sao_Paulo')
    call(:get, month: '2026-13')
    expect(body['payload'].pluck('id')).to eq([december.id, november.id])
  end

  describe 'reading from the network' do
    let(:url) { "#{base}/sync" }
    let(:reader) { instance_double(Instagram::Comments::Reader) }

    before { allow(Instagram::Comments::Reader).to receive(:new).with(inbox: inbox).and_return(reader) }

    it 'gives the posts read and the cursor of the next page' do
      post = create(:instagram_post, inbox: inbox)
      allow(reader).to receive(:posts).with(after: 'abc').and_return([[post], 'def'])

      call(:post, url, inbox_id: inbox.id, after: 'abc')

      expect(body['payload'].pluck('id')).to eq([post.id])
      expect(body['meta']).to eq('after' => 'def')
    end

    it 'says why the network refused' do
      allow(reader).to receive(:posts).and_raise(Instagram::GraphClient::Error.new(:permission))

      call(:post, url, inbox_id: inbox.id)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(body).to include('code' => 'permission', 'error' => be_present)
    end

    it 'does not read an inbox of another account' do
      call(:post, url, inbox_id: create(:inbox).id)

      expect(response).to have_http_status(:not_found)
    end
  end

  it 'is not for who only answers' do
    call(:get, user: create(:user, account: account, role: :agent))

    expect(response).to have_http_status(:unauthorized)
  end
end

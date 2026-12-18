require 'rails_helper'

RSpec.describe 'Tracked links of the ads', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let!(:link) { create(:crm_ad_link, account: account) }
  let(:base) { "/api/v1/accounts/#{account.id}/crm/ad_links" }
  let(:attributes) { { name: 'Promo', title: 'Loja', description: '', message: 'Oi', inbox_id: link.inbox_id } }

  def call(verb, path = base, user: admin, **params)
    public_send(verb, path, params: params, headers: user.create_new_auth_token, as: :json)
  end

  it 'lists the links of the account with the WhatsApp inboxes that can have one' do
    create(:crm_ad_link)
    create(:inbox, account: account)

    call(:get)

    expect(response).to have_http_status(:ok)
    body = response.parsed_body
    expect(body['payload'].sole).to include('id' => link.id, 'url' => link.url, 'clicks_count' => 0, 'conversations_count' => 0,
                                            'inbox_name' => link.inbox.name)
    expect(body['meta']).to include('url_suffix' => 'c={campaignid}&g={adgroupid}&ad={creative}',
                                    'inboxes' => [{ 'id' => link.inbox_id, 'name' => link.inbox.name, 'phone' => link.phone }])
  end

  it 'creates, changes and deletes a link' do
    call(:post, **attributes)
    expect(response).to have_http_status(:created)
    created = CrmAdLink.find(response.parsed_body['payload']['id'])
    expect(created).to have_attributes(account_id: account.id, name: 'Promo', description: nil)

    slug = created.slug
    call(:patch, "#{base}/#{created.id}", title: 'Loja nova', slug: 'meu', clicks_count: 99)
    expect(created.reload).to have_attributes(title: 'Loja nova', slug: slug, clicks_count: 0)

    call(:delete, "#{base}/#{created.id}")
    expect(response).to have_http_status(:no_content)
    expect(CrmAdLink.exists?(created.id)).to be(false)
  end

  it 'says what is wrong and never takes an inbox of another account' do
    call(:post, **attributes, inbox_id: create(:crm_ad_link).inbox_id, name: '')

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body['attributes']).to contain_exactly('name', 'inbox_id')
  end

  it 'is only for the administrators of the account, with the ads module on' do
    other = create(:crm_ad_link)
    call(:patch, "#{base}/#{other.id}", title: 'x')
    expect(response).to have_http_status(:not_found)

    [[:get, base], [:post, base], [:patch, "#{base}/#{link.id}"], [:delete, "#{base}/#{link.id}"]].each do |verb, path|
      call(verb, path, user: agent)
      expect(response).to have_http_status(:unauthorized)
    end
    account.disable_features!('crm_ads')
    call(:get)
    expect(response).to have_http_status(:forbidden)
  end
end

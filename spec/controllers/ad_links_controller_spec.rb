require 'rails_helper'

RSpec.describe 'Public page of a tracked link', type: :request do
  let(:account) { create(:account, locale: 'pt_BR') }
  let(:link) { create(:crm_ad_link, account: account, title: 'Loja <b>Teste</b>', description: "Linha um\nLinha dois") }

  it 'shows the business and the button, and writes nothing' do
    expect { get "/l/#{link.slug}?gclid=abc&c=7001" }.not_to change(CrmAdLinkClick, :count)

    expect(response).to have_http_status(:ok)
    expect(response.headers).to include('Referrer-Policy' => 'no-referrer', 'X-Robots-Tag' => 'noindex, nofollow', 'Cache-Control' => 'no-store')
    expect(response.body).to include('Loja &lt;b&gt;Teste&lt;/b&gt;', 'Linha um', "+#{link.phone}", 'Conversar no WhatsApp',
                                     "action=\"/l/#{link.slug}?gclid=abc&amp;c=7001\"")
    expect(response.body).not_to include(link.name)
  end

  it 'keeps the click of the button and opens WhatsApp with its code' do
    expect { post "/l/#{link.slug}?gclid=abc&c=7001&g=8001&ad=600100" }.to change(CrmAdLinkClick, :count).by(1)

    click = CrmAdLinkClick.last
    expect(click).to have_attributes(ad_link_id: link.id, gclid: 'abc', campaign_id: '7001', ad_group_id: '8001', creative_id: '600100')
    expect(response).to have_http_status(:see_other)
    expect(response.location).to eq(link.whatsapp_url(click.code))
  end

  it 'answers with a plain page for a link that does not exist or an account without ads' do
    slugs = ['naoexiste2', link.slug]
    allow(AccountModules).to receive(:enabled?).and_return(false)

    slugs.each do |slug|
      get "/l/#{slug}"
      expect(response).to have_http_status(:not_found)
      expect { post "/l/#{slug}" }.not_to change(CrmAdLinkClick, :count)
      expect(response).to have_http_status(:not_found)
      expect(response.body).not_to include('Loja')
    end
  end
end

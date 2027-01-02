require 'rails_helper'

# The whole way of a short link, through every layer of the product: the address of the links
# opens the links and nothing else, and the links do not exist on the address of the panel.
RSpec.describe 'Short links on their own address', type: :request do
  let(:account) { create(:account) }
  let!(:link) { create(:short_link, account: account, slug: 'promo-2027', destination_url: 'https://shop.example.com/offer?ref=1') }
  let(:phone) do
    'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1'
  end
  # A browser name longer than the browser gem reads (2,048 bytes): it is of no person, and stops no link.
  let(:too_long) { "#{phone} #{'x' * 3_000}" }

  around { |example| with_modified_env(SHORT_LINKS_DOMAIN: 'go.example.com') { example.run } }

  # `raw` is what arrives exactly as it is: the `query` after the question mark, also what the
  # address of a test could not carry, and a `body` sent along, which a link never reads.
  def open_link(path, host: 'go.example.com', verb: :get, raw: {}, **headers)
    host! host
    env = { 'QUERY_STRING' => raw[:query] }.compact
    if raw[:body]
      env['rack.input'] = StringIO.new(raw[:body])
      env['CONTENT_LENGTH'] = raw[:body].bytesize.to_s
    end
    public_send(verb, path, headers: { 'User-Agent' => phone }.merge(headers), env: env)
    response
  end

  describe 'opening a link' do
    it 'goes to the destination and counts the opening' do
      expect { open_link('/promo-2027', 'Referer' => 'https://www.social.example/p/1') }.to change(ShortLinkClick, :count).by(1)

      expect(response).to have_http_status(:found)
      expect(response.headers['Location']).to eq('https://shop.example.com/offer?ref=1')
      expect(link.reload).to have_attributes(clicks_count: 1, last_clicked_at: be_within(1.minute).of(Time.current))
      expect(ShortLinkClick.last)
        .to have_attributes(short_link_id: link.id, account_id: account.id, device: 'mobile', referrer_host: 'social.example')
    end

    it 'is a redirect that nobody keeps, out of the searches, and leaves no cookie' do
      open_link('/promo-2027')

      expect(response.headers['Cache-Control']).to eq('no-store')
      expect(response.headers['X-Robots-Tag']).to eq('noindex, nofollow')
      expect(response.headers['Set-Cookie']).to be_blank
    end

    it 'opens whatever the case and with a bar at the end' do
      expect(open_link('/PROMO-2027').headers['Location']).to eq('https://shop.example.com/offer?ref=1')
      expect(open_link('/promo-2027/').headers['Location']).to eq('https://shop.example.com/offer?ref=1')
      expect(link.reload.clicks_count).to eq(2)
    end

    it 'adds the campaign of the link and the click id of the ad, and nothing else of what came' do
      link.update!(utm_source: 'Newsletter', utm_campaign: 'Verão 2027')

      open_link('/promo-2027?gclid=Cj0_abc-1.2&next=https://evil.example&utm_source=other')

      expect(response.headers['Location']).to eq('https://shop.example.com/offer?ref=1&utm_source=newsletter&utm_campaign=verao-2027&gclid=Cj0_abc-1.2')
    end

    it 'opens whatever came after the question mark, and still passes on the click id of the ad' do
      unreadable = ['off=10%', 'q=%E7%E3o', 'a=%zz', 'a=1&a[b]=2', 'a[]=1&a[b]=2', "q=\xE7\xE3o".b, '%', '&&=&;', "a=#{'%' * 3_000}"]

      unreadable.each do |query|
        open_link('/promo-2027', raw: { query: "#{query}&gclid=Cj0_abc-1.2" })

        expect(response).to have_http_status(:found), query.inspect
        expect(response.headers['Location']).to eq('https://shop.example.com/offer?ref=1&gclid=Cj0_abc-1.2'), query.inspect
      end
      expect(link.reload.clicks_count).to eq(unreadable.size)
    end

    it 'opens the same way whatever kind of answer is asked for, and whatever is sent along' do
      # Each one is the headers of a request and, for some, what it sends along.
      strange = [
        [{ 'Accept' => 'junk' }], [{ 'Accept' => '*' }], [{ 'Accept' => "text/\xFFhtml".b }], [{ 'Accept' => 'application/json' }],
        [{ 'Accept' => 'image/webp' }], [{ 'Content-Type' => 'junk' }], [{ 'Content-Type' => 'application/json' }, '{'],
        [{ 'Content-Type' => 'application/x-www-form-urlencoded' }, 'a=%zz&a=1&a[b]=2'],
        [{ 'Content-Type' => 'multipart/form-data; boundary=x' }, 'junk']
      ]

      strange.each do |headers, body|
        expect(open_link('/promo-2027', raw: { body: body }, **headers)).to have_http_status(:found), headers.inspect
        expect(response.headers['Location']).to eq('https://shop.example.com/offer?ref=1'), headers.inspect
        expect(open_link('/nothing-here', raw: { body: body }, **headers)).to have_http_status(:not_found), headers.inspect
        expect(response.body).to include('<title>Link not found</title>'), headers.inspect
      end
      expect(link.reload.clicks_count).to eq(strange.size)
    end

    it 'opens but does not count what is not a person opening it' do
      previews = ['WhatsApp/2.23.20.0', 'facebookexternalhit/1.1 (+http://www.facebook.com/externalhit_uatext.php)', 'TelegramBot (like TwitterBot)',
                  'Mozilla/5.0 (compatible; Googlebot/2.1; +http://www.google.com/bot.html)', 'curl/8.5.0', '', too_long]

      expect do
        previews.each { |agent| expect(open_link('/promo-2027', 'User-Agent' => agent)).to have_http_status(:found), agent }
        expect(open_link('/promo-2027', verb: :head)).to have_http_status(:found)
        expect(open_link('/promo-2027', 'Sec-Purpose' => 'prefetch;prerender')).to have_http_status(:found)
      end.not_to change(ShortLinkClick, :count)
      expect(link.reload.clicks_count).to eq(0)
    end

    it 'still opens when the count fails, as it has no limit of clicks to keep' do
      allow(ShortLink).to receive(:take_click).and_raise(ActiveRecord::StatementInvalid)
      expect(open_link('/promo-2027')).to have_http_status(:found)

      allow(ShortLink).to receive(:take_click).and_call_original
      allow(ShortLinkClick).to receive(:create!).and_raise(ActiveRecord::StatementInvalid)
      expect(open_link('/promo-2027')).to have_http_status(:found)
      expect(link.reload.clicks_count).to eq(1)
    end
  end

  describe 'a link with a limit of clicks' do
    let(:robots) do
      ['WhatsApp/2.23.20.0', 'facebookexternalhit/1.1 (+http://www.facebook.com/externalhit_uatext.php)',
       'Mozilla/5.0 (compatible; Googlebot/2.1; +http://www.google.com/bot.html)', 'curl/8.5.0', '', too_long]
    end

    def expect_gone
      expect(response).to have_http_status(:gone)
      expect(response.body).to include('<title>This link is no longer available</title>')
      expect(response.headers).to include('Cache-Control' => 'no-store', 'X-Robots-Tag' => 'noindex, nofollow')
      expect(response.headers['Location']).to be_nil
    end

    it 'opens for as many people as its limit, and answers like an expired link from then on' do
      link.update!(max_clicks: 2)

      2.times { expect(open_link('/promo-2027').headers['Location']).to eq('https://shop.example.com/offer?ref=1') }
      expect(link.reload).to have_attributes(clicks_count: 2, state: 'limit_reached')

      2.times do
        open_link('/promo-2027')
        expect_gone
      end
      expect(link.reload.clicks_count).to eq(2)
      expect(ShortLinkClick.count).to eq(2)
    end

    it 'does not spend a click with a preview, a robot or a prefetch: the one click is still there for a person' do
      link.update!(max_clicks: 1)

      robots.each { |agent| expect(open_link('/promo-2027', 'User-Agent' => agent)).to have_http_status(:found), agent }
      expect(open_link('/promo-2027', verb: :head)).to have_http_status(:found)
      expect(open_link('/promo-2027', 'Sec-Purpose' => 'prefetch;prerender')).to have_http_status(:found)
      expect(link.reload).to have_attributes(clicks_count: 0, state: 'on')

      expect(open_link('/promo-2027').headers['Location']).to eq('https://shop.example.com/offer?ref=1')
      expect(link.reload).to have_attributes(clicks_count: 1, state: 'limit_reached')
    end

    it 'is closed to a preview, a robot and a prefetch too after the last click' do
      link.update!(max_clicks: 1)
      open_link('/promo-2027')

      robots.each do |agent|
        open_link('/promo-2027', 'User-Agent' => agent)
        expect_gone
      end
      expect(open_link('/promo-2027', verb: :head)).to have_http_status(:gone)
      expect(open_link('/promo-2027', 'Sec-Purpose' => 'prefetch;prerender')).to have_http_status(:gone)
      expect(link.reload.clicks_count).to eq(1)
      expect(ShortLinkClick.count).to eq(1)
    end

    it 'gives the last click to one opening only when two come at the same moment' do
      link.update!(max_clicks: 1)
      # The other opening takes the click after this one read the link, which still had it.
      allow(ShortLink).to(receive(:find_by).and_wrap_original { |find, *args| find.call(*args).tap { ShortLink.take_click(link.id) } })

      open_link('/promo-2027')

      expect_gone
      expect(link.reload.clicks_count).to eq(1)
      expect(ShortLinkClick.count).to eq(0)
    end

    it 'opens again when the limit is raised or taken away' do
      link.update!(max_clicks: 1)
      expect(open_link('/promo-2027')).to have_http_status(:found)
      expect(open_link('/promo-2027')).to have_http_status(:gone)

      link.reload.update!(max_clicks: 2)
      expect(open_link('/promo-2027')).to have_http_status(:found)
      expect(open_link('/promo-2027')).to have_http_status(:gone)

      link.reload.update!(max_clicks: nil)
      expect(open_link('/promo-2027')).to have_http_status(:found)
      expect(link.reload.clicks_count).to eq(3)
    end

    it 'asks to try again, and opens nothing, when the click could not be counted' do
      account.update!(locale: 'pt_BR')
      link.update!(max_clicks: 5)
      allow(ShortLink).to receive(:take_click).and_raise(ActiveRecord::StatementInvalid)

      open_link('/promo-2027')

      expect(response).to have_http_status(:service_unavailable)
      expect(response.body).to include('<title>Não foi possível abrir este link agora</title>', 'Tente de novo em instantes.')
      expect(response.headers['Location']).to be_nil
      expect(response.headers['Cache-Control']).to eq('no-store')
      expect(ShortLinkClick.count).to eq(0)

      open_link('/promo-2027', 'User-Agent' => robots.first)
      expect(response).to have_http_status(:found)
    end
  end

  describe 'a link that does not open' do
    def expect_page(status, title)
      expect(response).to have_http_status(status)
      expect(response.body).to include("<title>#{title}</title>")
      expect_closed_headers(response.headers)
    end

    # A page that loads nothing, that nobody keeps, out of the searches, without a cookie.
    def expect_closed_headers(headers)
      expect(headers['Content-Security-Policy']).to start_with("default-src 'none'")
      expect(headers).to include('Cache-Control' => 'no-store', 'X-Robots-Tag' => 'noindex, nofollow')
      expect(headers['Set-Cookie']).to be_blank
      expect(headers['Location']).to be_nil
    end

    it 'says "not found" for an ending nobody has, and for the bare address' do
      open_link('/nothing-here')
      expect_page(:not_found, 'Link not found')

      open_link('/')
      expect_page(:not_found, 'Link not found')

      open_link('/nothing-here', raw: { query: 'a=%zz&off=10%' })
      expect_page(:not_found, 'Link not found')
    end

    it 'says it is no longer available when it was turned off, expired or deleted' do
      link.update!(active: false)
      open_link('/promo-2027')
      expect_page(:gone, 'This link is no longer available')

      link.update!(active: true, expires_at: 1.hour.from_now)
      travel_to(2.hours.from_now) { open_link('/promo-2027') }
      expect_page(:gone, 'This link is no longer available')

      link.destroy!
      open_link('/promo-2027')
      expect_page(:gone, 'This link is no longer available')
      expect(ShortLinkClick.count).to eq(0)
    end

    it 'does not open the links of a suspended account' do
      account.update!(status: :suspended)

      open_link('/promo-2027')

      expect_page(:gone, 'This link is no longer available')
    end

    it 'does not go round in circles when the address of the links became the one of the destination' do
      with_modified_env(SHORT_LINKS_DOMAIN: 'shop.example.com') { open_link('/promo-2027', host: 'shop.example.com') }

      expect_page(:gone, 'This link is no longer available')
      expect(link.reload.clicks_count).to eq(0)
    end

    it 'speaks the language of the account of the link, or the one of the browser' do
      account.update!(locale: 'pt_BR')
      link.update!(active: false)
      open_link('/promo-2027')
      expect_page(:gone, 'Este link não está mais disponível')
      expect(response.body).to include('<html lang="pt-BR"')

      open_link('/nothing-here', 'Accept-Language' => 'pt-BR,pt;q=0.9,en;q=0.8')
      expect_page(:not_found, 'Link não encontrado')

      open_link('/nothing-here', 'Accept-Language' => 'xx-YY, *;q=0.5')
      expect_page(:not_found, 'Link not found')
    end
  end

  describe 'the address of the links' do
    it 'serves nothing of the product: no panel, no login, no API, no files' do
      ['/app/login', '/app/accounts/1/dashboard', '/api/v1/profile', '/super_admin/sign_in', '/404.html', '/favicon.ico',
       '/swagger/index.html', '/hc/anything', '/survey/responses/abc', '/l/abc', '/short-links-gate/promo-2027'].each do |path|
        expect(open_link(path)).to have_http_status(:not_found), path
        expect(response.body).to eq("Not found\n"), path
        expect(response.headers['Set-Cookie']).to be_blank, path
      end
      expect(link.reload.clicks_count).to eq(0)
    end

    it 'has no login, no API and no cable behind the names that look like a link' do
      %w[/api /app /auth /cable /health /login /super_admin /swagger /robots].each do |path|
        expect(open_link(path)).to have_http_status(:not_found), path
        expect(response.body).to include('<title>Link not found</title>'), path
      end
    end

    it 'takes nothing that is sent to it' do
      host! 'go.example.com'
      post '/auth/sign_in', params: { email: 'someone@example.com', password: 'Password1!' }

      expect(response).to have_http_status(:not_found)
      expect(response.body).to eq("Not found\n")
      expect(response.headers).not_to have_key('access-token')
    end

    it 'is the same when a proxy tells the address in a header' do
      told = { 'X-Forwarded-Host' => 'go.example.com' }

      expect(open_link('/promo-2027', host: 'internal.example', **told)).to have_http_status(:found)
      expect(open_link('/api/v1/profile', host: 'internal.example', **told).body).to eq("Not found\n")
    end
  end

  describe 'the address of the panel' do
    it 'does not open the links, by their ending or by the inner path' do
      ['/promo-2027', '/short-links-gate', '/short-links-gate/promo-2027'].each do |path|
        expect(open_link(path, host: 'app.example.com')).to have_http_status(:not_found), path
        expect(response.headers['Location']).to be_nil
      end
      expect(link.reload.clicks_count).to eq(0)
    end

    it 'keeps serving the product' do
      expect(open_link('/api', host: 'app.example.com')).to have_http_status(:ok)
    end
  end

  describe 'an installation without an address for the links' do
    around { |example| with_modified_env(SHORT_LINKS_DOMAIN: nil) { example.run } }

    it 'treats that name as any other: the product answers and no link opens' do
      expect(open_link('/api')).to have_http_status(:ok)
      expect(open_link('/promo-2027')).to have_http_status(:not_found)
      expect(open_link('/short-links-gate/promo-2027')).to have_http_status(:not_found)
      expect(link.reload.clicks_count).to eq(0)
    end
  end
end

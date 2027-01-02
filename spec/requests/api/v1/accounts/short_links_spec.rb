require 'rails_helper'

RSpec.describe 'Short links API', type: :request do
  let(:account) { create(:account) }
  let(:other_account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator, name: 'Ana Admin') }
  let(:with_links) { person_with('chat', 'links') }
  let(:without_links) { person_with('chat', 'social') }
  let(:link) { create(:short_link, account: account, slug: 'promo', title: 'Summer sale') }
  let(:foreign_link) { create(:short_link, account: other_account, slug: 'foreign') }

  around { |example| with_modified_env(SHORT_LINKS_DOMAIN: 'go.example.com') { example.run } }

  def person_with(*systems)
    create(:user, account: account, role: :agent).tap do |user|
      user.account_users.find_by(account: account).update!(systems: systems)
    end
  end

  def api(verb, path = '', user: with_links, headers: user&.create_new_auth_token, **params)
    public_send(verb, "/api/v1/accounts/#{account.id}/short_links#{path}", params: params, headers: headers, as: verb == :get ? nil : :json)
    response
  end

  def payload
    response.parsed_body['payload']
  end

  def meta
    response.parsed_body['meta']
  end

  def text(key, **)
    I18n.t("short_links.errors.#{key}", **)
  end

  def every_request
    [[:get, ''], [:get, '/report'], [:get, '/campaigns'], [:post, ''], [:get, "/#{link.id}"], [:patch, "/#{link.id}"], [:delete, "/#{link.id}"]]
  end

  describe 'who opens it' do
    it 'is of who has the Links system: an administrator, or a person an administrator gave it to' do
      [admin, with_links].each do |user|
        every_request.first(3).each { |verb, path| expect(api(verb, path, user: user)).to have_http_status(:ok), "#{verb} #{path}" }
      end
    end

    it 'refuses who does not have the system, reads and writes' do
      every_request.each do |verb, path|
        expect(api(verb, path, user: without_links, destination_url: 'https://shop.example.com')).to have_http_status(:forbidden), "#{verb} #{path}"
        expect(response.parsed_body).to eq('error' => 'You do not have access to the Short links system in this account.',
                                           'code' => 'system_not_allowed')
      end
      expect(ShortLink.pluck(:slug)).to eq(['promo'])
    end

    it 'does not exist in an installation without an address for the links, not even for an administrator' do
      people = [admin, with_links]
      requests = every_request

      with_modified_env(SHORT_LINKS_DOMAIN: nil) do
        people.each do |user|
          requests.each do |verb, path|
            expect(api(verb, path, user: user, destination_url: 'https://shop.example.com')).to have_http_status(:not_found), "#{verb} #{path}"
            expect(response.parsed_body)
              .to eq('error' => 'The Short links system is not set up in this installation.', 'code' => 'system_unavailable')
          end
        end
      end
      expect(ShortLink.pluck(:slug)).to eq(['promo'])
    end

    it 'is answered in the language of the account' do
      account.update!(locale: 'pt_BR')

      expect(api(:get, '', user: without_links).parsed_body['error']).to eq('Você não tem acesso ao sistema Links curtos nesta conta.')
      expect(api(:post, '', destination_url: 'ftp://files.example.com').parsed_body['message'])
        .to eq('Informe um endereço válido, começando com http:// ou https://.')
      with_modified_env(SHORT_LINKS_DOMAIN: nil) do
        expect(api(:get, '', user: admin).parsed_body['error']).to eq('O sistema Links curtos não está configurado nesta instalação.')
      end
    end

    it 'needs a login, and a bot does not get in' do
      bot = create(:agent_bot, account: account)

      expect(api(:get, '', user: nil, headers: {})).to have_http_status(:unauthorized)
      expect(api(:get, '', user: nil, headers: { api_access_token: bot.access_token.token })).to have_http_status(:unauthorized)
      expect(api(:post, '', user: nil, headers: { api_access_token: bot.access_token.token }, destination_url: 'https://shop.example.com'))
        .to have_http_status(:unauthorized)
      expect(ShortLink.count).to eq(0)
    end

    it 'works with the token of the API of the person' do
      api(:post, '', user: nil, headers: { api_access_token: with_links.access_token.token }, destination_url: 'https://shop.example.com/a')

      expect(response).to have_http_status(:created)
      expect(payload['created_by']).to eq('id' => with_links.id, 'name' => with_links.name)
    end

    it 'keeps the links of each account apart' do
      expect(api(:get, "/#{foreign_link.id}")).to have_http_status(:not_found)
      expect(api(:patch, "/#{foreign_link.id}", title: 'Mine now')).to have_http_status(:not_found)
      expect(api(:delete, "/#{foreign_link.id}")).to have_http_status(:not_found)
      expect(foreign_link.reload.title).to be_nil

      api(:get, '')
      expect(payload).to eq([])
      expect(meta).to include('count' => 0, 'total' => 0)
    end
  end

  describe 'creating' do
    it 'makes a link with a random ending from only the address' do
      freeze_time do
        expect { api(:post, '', user: admin, destination_url: 'shop.example.com/offer') }.to change(account.short_links, :count).by(1)

        expect(response).to have_http_status(:created)
        created = ShortLink.last
        expect(created.slug).to match(/\A[2-9bcdfghjkmnpqrstvwyz]{7}\z/)
        expect(payload).to eq(
          'id' => created.id, 'slug' => created.slug, 'short_url' => "https://go.example.com/#{created.slug}",
          'destination_url' => 'https://shop.example.com/offer', 'target_url' => 'https://shop.example.com/offer', 'title' => nil,
          'active' => true, 'state' => 'on', 'clicks_count' => 0, 'max_clicks' => nil, 'utm_source' => nil, 'utm_medium' => nil,
          'utm_campaign' => nil, 'utm_term' => nil, 'utm_content' => nil, 'expires_at' => nil, 'last_clicked_at' => nil,
          'created_at' => Time.current.to_i, 'updated_at' => Time.current.to_i, 'created_by' => { 'id' => admin.id, 'name' => 'Ana Admin' }
        )
      end
    end

    it 'makes a link with a chosen ending, a name, a validity, a limit of clicks and a campaign' do
      api(:post, '', destination_url: 'https://shop.example.com/offer?ref=1', slug: 'Promo-2031', title: '  Summer   sale ',
                     expires_at: '2031-05-20T18:30:00-03:00', max_clicks: 500, utm_source: 'Instagram', utm_medium: 'Redes Sociais',
                     utm_campaign: 'Promoção de Verão')

      expect(response).to have_http_status(:created)
      expect(payload).to include(
        'slug' => 'promo-2031', 'short_url' => 'https://go.example.com/promo-2031', 'title' => 'Summer sale',
        'expires_at' => Time.utc(2031, 5, 20, 21, 30).to_i, 'max_clicks' => 500, 'utm_source' => 'instagram', 'utm_medium' => 'redes-sociais',
        'utm_campaign' => 'promocao-de-verao', 'state' => 'on',
        'target_url' => 'https://shop.example.com/offer?ref=1&utm_source=instagram&utm_medium=redes-sociais&utm_campaign=promocao-de-verao'
      )
    end

    it 'tells what is wrong and in which field' do
      link
      {
        { destination_url: '' } => [text(:destination_blank), %w[destination_url]],
        { destination_url: 'javascript:alert(1)' } => [text(:destination_invalid), %w[destination_url]],
        { destination_url: 'https://go.example.com/promo' } => [text(:destination_own), %w[destination_url]],
        { destination_url: 'https://shop.example.com', slug: 'PROMO' } => [text(:slug_taken), %w[slug]],
        { destination_url: 'https://shop.example.com', slug: 'a b' } => [text(:slug_invalid), %w[slug]],
        { destination_url: 'https://shop.example.com', slug: 'admin' } => [text(:slug_reserved), %w[slug]],
        { destination_url: 'https://shop.example.com', expires_at: 'tomorrow' } => [text(:expires_invalid), %w[expires_at]],
        { destination_url: 'https://shop.example.com', expires_at: '2020-01-01T00:00:00Z' } => [text(:expires_past), %w[expires_at]],
        { destination_url: 'https://shop.example.com', title: 'a' * 121 } => [text(:title_long, max: 120), %w[title]],
        { destination_url: 'https://shop.example.com', active: nil } => [text(:active_invalid), %w[active]],
        { destination_url: 'https://shop.example.com', expires_at: '99999-01-01T00:00:00Z' } => [text(:expires_invalid), %w[expires_at]],
        { destination_url: "https://shop.example.com/a\u0000b" } => [text(:destination_invalid), %w[destination_url]],
        { destination_url: 'https://shop.example.com\\@evil.example/' } => [text(:destination_invalid), %w[destination_url]],
        { destination_url: "https://shop.example.com/#{'ã' * 400}" } => [text(:destination_long, max: 2_048), %w[destination_url]],
        { destination_url: 'https://shop.example.com', slug: "pro\u0000mo" } => [text(:slug_invalid), %w[slug]],
        { destination_url: 'nothing', slug: '!', utm_source: 'a' * 101 } =>
          ["#{text(:tag_long, max: 100)} #{text(:destination_invalid)} #{text(:slug_invalid)}", %w[utm_source destination_url slug]]
      }.each do |params, (message, attributes)|
        expect(api(:post, '', **params)).to have_http_status(:unprocessable_content), params.to_s
        expect(response.parsed_body).to eq('message' => message, 'attributes' => attributes), params.to_s
      end
      expect(ShortLink.count).to eq(1)
    end

    it 'takes the limit of clicks as a whole number, in a number or in a text, and nothing in its place as no limit' do
      { 1 => 1, '250' => 250, ' 40 ' => 40, 1_000_000_000 => 1_000_000_000, 7.0 => 7, '' => nil, nil => nil }.each do |sent, kept|
        expect(api(:post, '', destination_url: 'https://shop.example.com', max_clicks: sent)).to have_http_status(:created), sent.inspect
        expect(payload).to include('max_clicks' => kept, 'state' => 'on'), sent.inspect
      end
    end

    # Whatever comes in the place of a validity: a link is never left without the end that was asked for.
    it 'refuses a limit of clicks it cannot read, also when it is a list or an object' do
      limits = [0, -3, '1.5', 2.5, 'ten', '1e3', '1,000', true, false, 1_000_000_001, 10**30, [5], ['5'], [], { a: 5 }, [[5]]]

      limits.each do |limit|
        expect(api(:post, '', destination_url: 'https://shop.example.com', max_clicks: limit)).to have_http_status(:unprocessable_content)
        expect(response.parsed_body).to eq('message' => text(:max_clicks_invalid), 'attributes' => %w[max_clicks]), limit.inspect
        expect(api(:patch, "/#{link.id}", max_clicks: limit, title: 'Renamed')).to have_http_status(:unprocessable_content), limit.inspect
      end
      expect(ShortLink.pluck(:slug)).to eq(['promo'])
      expect(link.reload).to have_attributes(max_clicks: nil, title: 'Summer sale')
    end

    it 'refuses a date it cannot read, also when it is a number, a list or an object' do
      dates = ['tomorrow', 1_893_456_000, true, ['2031-05-20T18:30:00Z'], [], { a: 1 }, { year: 2031 }]

      dates.each do |date|
        expect(api(:post, '', destination_url: 'https://shop.example.com', expires_at: date)).to have_http_status(:unprocessable_content)
        expect(response.parsed_body).to eq('message' => text(:expires_invalid), 'attributes' => %w[expires_at]), date.inspect
        expect(api(:patch, "/#{link.id}", expires_at: date, title: 'Renamed')).to have_http_status(:unprocessable_content), date.inspect
      end
      expect(api(:post, '', destination_url: 'nothing', expires_at: [1], max_clicks: [1]).parsed_body)
        .to eq('message' => "#{text(:destination_invalid)} #{text(:expires_invalid)} #{text(:max_clicks_invalid)}",
               'attributes' => %w[destination_url expires_at max_clicks])
      expect(ShortLink.pluck(:slug)).to eq(['promo'])
      expect(link.reload).to have_attributes(expires_at: nil, title: 'Summer sale')
    end

    it 'keeps the destination as it was typed, and takes out of the name what is not text' do
      api(:post, '', destination_url: 'https://shop.example.com/a%2Bb.pdf?file=a%2Fb&off=10%', title: "Summer\u0000 sale")

      expect(response).to have_http_status(:created)
      expect(payload).to include('destination_url' => 'https://shop.example.com/a%2Bb.pdf?file=a%2Fb&off=10%25', 'title' => 'Summer sale',
                                 'target_url' => 'https://shop.example.com/a%2Bb.pdf?file=a%2Fb&off=10%25')
    end

    it 'takes only what the form has' do
      api(:post, '', destination_url: 'https://shop.example.com', account_id: other_account.id, clicks_count: 999, created_by_id: admin.id,
                     last_clicked_at: '2031-01-01T00:00:00Z', created_at: '2020-01-01T00:00:00Z')

      expect(response).to have_http_status(:created)
      expect(ShortLink.last).to have_attributes(account_id: account.id, clicks_count: 0, created_by_id: with_links.id, last_clicked_at: nil)
      expect(ShortLink.last.created_at).to be_within(1.minute).of(Time.current)
    end

    it 'stops at the limit of links of the account' do
      stub_const('ShortLink::MAX_PER_ACCOUNT', 1)
      link

      expect(api(:post, '', destination_url: 'https://shop.example.com')).to have_http_status(:unprocessable_content)
      expect(response.parsed_body).to eq('message' => text(:too_many, max: 1), 'attributes' => %w[base])
    end

    it 'says that the ending is taken when two people ask for the same one at the same moment' do
      link
      allow(ShortLink).to receive(:slug_taken?).and_return(false)

      expect(api(:post, '', destination_url: 'https://shop.example.com', slug: 'promo')).to have_http_status(:unprocessable_content)
      expect(response.parsed_body).to eq('message' => text(:slug_taken), 'attributes' => %w[slug])
    end
  end

  describe 'changing' do
    it 'changes the destination, the name, the validity, the limit of clicks and the campaign, and turns the link off and on' do
      api(:patch, "/#{link.id}", destination_url: 'shop.example.com/new', title: 'Winter sale', expires_at: '2031-05-20T21:30:00.000Z',
                                 max_clicks: 250, utm_campaign: 'Winter', active: false)

      expect(response).to have_http_status(:ok)
      expect(payload).to include('id' => link.id, 'slug' => 'promo', 'destination_url' => 'https://shop.example.com/new', 'title' => 'Winter sale',
                                 'expires_at' => Time.utc(2031, 5, 20, 21, 30).to_i, 'max_clicks' => 250, 'utm_campaign' => 'winter',
                                 'active' => false, 'state' => 'off')

      api(:patch, "/#{link.id}", active: true, expires_at: nil, max_clicks: nil, title: '', utm_campaign: '')
      expect(payload).to include('active' => true, 'state' => 'on', 'expires_at' => nil, 'max_clicks' => nil, 'title' => nil, 'utm_campaign' => nil)
    end

    it 'takes a new limit of clicks only above the clicks the link already has' do
      clicked = create(:short_link, account: account, clicks_count: 10)

      [10, 9, 1].each do |limit|
        expect(api(:patch, "/#{clicked.id}", max_clicks: limit, title: 'Renamed')).to have_http_status(:unprocessable_content), limit.to_s
        expect(response.parsed_body).to eq('message' => text(:max_clicks_reached), 'attributes' => %w[max_clicks])
      end
      expect(clicked.reload).to have_attributes(max_clicks: nil, title: nil)

      expect(api(:patch, "/#{clicked.id}", max_clicks: 11)).to have_http_status(:ok)
      expect(payload).to include('max_clicks' => 11, 'clicks_count' => 10, 'state' => 'on')
    end

    it 'shows a link that reached its limit, lets it be changed, and opens it again with a higher limit or without one' do
      reached = create(:short_link, account: account, max_clicks: 2)
      2.times { ShortLink.take_click(reached.id) }

      expect(api(:get, "/#{reached.id}").parsed_body['payload']).to include('state' => 'limit_reached', 'active' => true, 'clicks_count' => 2)
      expect(api(:patch, "/#{reached.id}", title: 'Renamed', max_clicks: 2).parsed_body['payload'])
        .to include('title' => 'Renamed', 'max_clicks' => 2, 'state' => 'limit_reached')
      expect(api(:patch, "/#{reached.id}", active: false).parsed_body['payload']).to include('state' => 'off')
      expect(api(:patch, "/#{reached.id}", active: true).parsed_body['payload']).to include('state' => 'limit_reached')

      expect(api(:patch, "/#{reached.id}", max_clicks: 3).parsed_body['payload']).to include('max_clicks' => 3, 'state' => 'on')
      ShortLink.take_click(reached.id)
      expect(api(:get, "/#{reached.id}").parsed_body['payload']).to include('state' => 'limit_reached', 'clicks_count' => 3)
      expect(api(:patch, "/#{reached.id}", max_clicks: '').parsed_body['payload']).to include('max_clicks' => nil, 'state' => 'on')
    end

    it 'never changes the ending' do
      api(:patch, "/#{link.id}", slug: 'other', title: 'Renamed')

      expect(response).to have_http_status(:ok)
      expect(link.reload).to have_attributes(slug: 'promo', title: 'Renamed')
    end

    it 'keeps what the request does not bring' do
      link.update!(utm_source: 'newsletter', expires_at: 2.days.from_now, max_clicks: 40)

      api(:patch, "/#{link.id}", title: 'Renamed')

      expect(link.reload).to have_attributes(title: 'Renamed', utm_source: 'newsletter', destination_url: 'https://shop.example.com/offer',
                                             max_clicks: 40)
      expect(link.expires_at).to be_present
    end

    it 'tells what is wrong, and changes nothing' do
      expect(api(:patch, "/#{link.id}", destination_url: 'https://user:secret@shop.example.com', expires_at: '2020-01-01T00:00:00Z'))
        .to have_http_status(:unprocessable_content)
      expect(response.parsed_body)
        .to eq('message' => "#{text(:destination_invalid)} #{text(:expires_past)}", 'attributes' => %w[destination_url expires_at])
      expect(link.reload).to have_attributes(destination_url: 'https://shop.example.com/offer', expires_at: nil)
    end

    it 'refuses a link that is neither on nor off, and keeps it as it was' do
      expect(api(:patch, "/#{link.id}", active: nil)).to have_http_status(:unprocessable_content)
      expect(response.parsed_body).to eq('message' => text(:active_invalid), 'attributes' => %w[active])
      expect(link.reload.active).to be(true)
    end
  end

  describe 'deleting' do
    before { ShortLinkClick.create!(short_link_id: link.id, account_id: account.id, device: 'mobile', created_at: 1.hour.ago) }

    it 'deletes the link at once, and the ending stays taken for the other accounts' do
      expect { api(:delete, "/#{link.id}") }.to have_enqueued_job(ShortLinks::ForgetClicksJob).with('short_link_id', link.id)

      expect(response).to have_http_status(:no_content)
      expect(ShortLink.where(id: link.id)).not_to exist
      expect(ShortLinkRetiredSlug.pluck(:slug, :account_id)).to eq([['promo', account.id]])
      expect(api(:get, "/#{link.id}")).to have_http_status(:not_found)
    end

    it 'takes its clicks out of the report at once, and out of the table right after' do
      expect(api(:get, '/report').parsed_body['payload']).to include('total' => 1)

      api(:delete, "/#{link.id}")

      expect(api(:get, '/report').parsed_body['payload']).to include('total' => 0, 'links' => [], 'sources' => [])
      expect(ShortLinkClick.count).to eq(1)

      perform_enqueued_jobs(only: ShortLinks::ForgetClicksJob)
      expect(ShortLinkClick.count).to eq(0)
    end
  end

  describe 'listing' do
    it 'lists the links of the account, the newest first, 25 per page' do
      links = Array.new(27) { |index| create(:short_link, account: account, created_at: index.minutes.ago) }
      foreign_link

      api(:get, '')
      expect(payload.pluck('id')).to eq(links.first(25).map(&:id))
      expect(meta).to eq('count' => 27, 'current_page' => 1, 'per_page' => 25, 'total' => 27, 'max_links' => 5_000,
                         'base_url' => 'https://go.example.com')

      api(:get, '', page: 2)
      expect(payload.pluck('id')).to eq(links.last(2).map(&:id))
      expect(meta).to include('count' => 27, 'current_page' => 2)

      %w[0 -3 abc].each { |page| expect(api(:get, '', page: page).parsed_body['meta']).to include('current_page' => 1) }
      expect(api(:get, '', page: 99).parsed_body['payload']).to eq([])
    end

    it 'filters by state, by campaign and by text, and sorts by clicks' do
      on = create(:short_link, account: account, title: 'Summer sale', utm_campaign: 'summer', clicks_count: 3, created_at: 3.hours.ago)
      off = create(:short_link, account: account, active: false, destination_url: 'https://shop.example.com/winter', clicks_count: 9,
                                created_at: 2.hours.ago)
      expired = create(:short_link, account: account, slug: 'old-one', utm_campaign: 'summer', expires_at: 1.minute.from_now, created_at: 1.hour.ago)
      reached = create(:short_link, account: account, max_clicks: 1, created_at: 4.hours.ago)
      ShortLink.take_click(reached.id)

      travel_to(5.minutes.from_now) do
        { { state: 'on' } => [on], { state: 'off' } => [off], { state: 'expired' } => [expired], { state: 'limit_reached' } => [reached],
          { state: 'other' } => [expired, off, on, reached], { campaign: 'summer' } => [expired, on], { campaign: 'summer', state: 'on' } => [on],
          { campaign: 'summer', state: 'limit_reached' } => [], { q: 'WINTER' } => [off], { q: 'old-' } => [expired], { q: 'summer sale' } => [on],
          { q: 'nothing like it' } => [], { sort: 'clicks' } => [off, on, reached, expired],
          { sort: 'unknown' } => [expired, off, on, reached] }.each do |params, found|
          api(:get, '', **params)

          expect(payload.pluck('id')).to eq(found.map(&:id)), params.to_s
          expect(meta).to include('count' => found.size, 'total' => 4), params.to_s
        end
        expect(api(:get, '', state: 'expired').parsed_body['payload'].first).to include('state' => 'expired', 'active' => true)
        expect(api(:get, '', state: 'limit_reached').parsed_body['payload'].first)
          .to include('state' => 'limit_reached', 'active' => true, 'clicks_count' => 1, 'max_clicks' => 1)
      end
    end

    it 'answers whatever comes in the place of the page, the text and the filters' do
      link
      [{ page: { a: 1 } }, { page: %w[2] }, { page: "1\u0000" }, { page: '9' * 40 }, { q: { a: 1 } }, { q: %w[promo] }, { campaign: { a: 1 } },
       { campaign: "a\u0000" }, { state: { a: 1 } }, { sort: %w[clicks] }, { sort: "clicks\u0000" }].each do |params|
        expect(api(:get, '', **params)).to have_http_status(:ok), params.to_s
      end
      expect(api(:get, '', q: "pro\u0000mo").parsed_body['payload'].pluck('slug')).to eq(['promo'])
      expect(api(:get, '', page: { a: 1 }).parsed_body['meta']).to include('current_page' => 1, 'count' => 1)
    end

    it 'shows one link' do
      api(:get, "/#{link.id}")

      expect(response).to have_http_status(:ok)
      expect(payload).to include('id' => link.id, 'slug' => 'promo', 'title' => 'Summer sale', 'created_by' => nil)
    end
  end

  describe 'the report' do
    it 'counts the openings of the links of the account, and only of this account' do
      ShortLinkClick.create!(short_link_id: link.id, account_id: account.id, device: 'mobile', referrer_host: 'social.example',
                             created_at: 1.hour.ago)
      ShortLinkClick.create!(short_link_id: foreign_link.id, account_id: other_account.id, device: 'desktop', created_at: 1.hour.ago)

      api(:get, '/report', days: 7, timezone: 'America/Sao_Paulo')

      expect(response).to have_http_status(:ok)
      expect(payload).to include('days' => 7, 'total' => 1, 'sources' => [{ 'host' => 'social.example', 'clicks' => 1 }])
      expect(payload['links']).to eq([{ 'id' => link.id, 'slug' => 'promo', 'title' => 'Summer sale', 'short_url' => 'https://go.example.com/promo',
                                        'clicks' => 1 }])
      expect(payload['by_day'].size).to eq(7)
      expect(payload['devices']).to eq([{ 'device' => 'mobile', 'clicks' => 1 }, { 'device' => 'desktop', 'clicks' => 0 },
                                        { 'device' => 'tablet', 'clicks' => 0 }, { 'device' => 'other', 'clicks' => 0 }])
    end

    it 'answers whatever comes in the place of the period, the link, the campaign and the time zone' do
      link
      [{ days: { a: 1 } }, { days: %w[7] }, { days: '9' * 40 }, { short_link_id: { a: 1 } }, { short_link_id: "#{link.id}\u0000" },
       { short_link_id: 'abc' }, { campaign: { a: 1 } }, { campaign: "a\u0000" }, { timezone: { a: 1 } }, { timezone: "UTC\u0000" }].each do |params|
        expect(api(:get, '/report', **params)).to have_http_status(:ok), params.to_s
      end
    end
  end

  describe 'the campaigns' do
    it 'lists the campaigns in use with their totals, and the sources and mediums already typed' do
      noon = Time.utc(2031, 5, 20, 12)
      create(:short_link, account: account, utm_campaign: 'summer', utm_source: 'instagram', utm_medium: 'social', clicks_count: 2)
      create(:short_link, account: account, utm_campaign: 'summer', utm_source: 'newsletter', utm_medium: 'email', clicks_count: 5,
                          last_clicked_at: noon)
      create(:short_link, account: account, utm_campaign: 'winter', utm_source: 'instagram')
      create(:short_link, account: account, utm_campaign: 'autumn', utm_source: 'instagram')
      create(:short_link, account: account, utm_source: 'flyer')
      create(:short_link, account: other_account, utm_campaign: 'foreign', utm_source: 'foreign', utm_medium: 'foreign', clicks_count: 50)

      api(:get, '/campaigns')

      expect(response).to have_http_status(:ok)
      expect(payload).to eq([
                              { 'name' => 'summer', 'links_count' => 2, 'clicks_count' => 7, 'last_clicked_at' => noon.to_i },
                              { 'name' => 'autumn', 'links_count' => 1, 'clicks_count' => 0, 'last_clicked_at' => nil },
                              { 'name' => 'winter', 'links_count' => 1, 'clicks_count' => 0, 'last_clicked_at' => nil }
                            ])
      expect(meta).to eq('sources' => %w[flyer instagram newsletter], 'mediums' => %w[email social])
    end
  end

  describe 'the activity log' do
    it 'tells who created, changed and deleted a link' do
      api(:post, '', user: admin, destination_url: 'https://shop.example.com', title: 'Summer sale')
      id = payload['id']
      api(:patch, "/#{id}", user: admin, active: false)
      api(:delete, "/#{id}", user: admin)

      rows = Audited::Audit.where(auditable_type: 'ShortLink', auditable_id: id).order(:id)
      expect(rows.map(&:action)).to eq(%w[create update destroy])
      expect(rows.map(&:user_id).uniq).to eq([admin.id])
      expect(rows.map { |row| [row.associated_type, row.associated_id] }.uniq).to eq([['Account', account.id]])
    end
  end
end

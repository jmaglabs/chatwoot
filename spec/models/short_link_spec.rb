require 'rails_helper'

RSpec.describe ShortLink do
  let(:account) { create(:account) }
  let(:other_account) { create(:account) }

  around { |example| with_modified_env(SHORT_LINKS_DOMAIN: 'go.example.com') { example.run } }

  def build_link(**attributes)
    build(:short_link, account: account, **attributes)
  end

  def errors_of(link, attribute)
    link.validate
    link.errors[attribute]
  end

  def text(key, **)
    I18n.t("short_links.errors.#{key}", **)
  end

  describe 'the ending' do
    it 'is random when none is chosen: seven characters that spell no word' do
      links = create_list(:short_link, 3, account: account)

      expect(links.map(&:slug)).to all(match(/\A[2-9bcdfghjkmnpqrstvwyz]{7}\z/))
      expect(links.map(&:slug).uniq.size).to eq(3)
      expect(links.first.short_url).to eq("https://go.example.com/#{links.first.slug}")
    end

    it 'leaves out of the random ones the vowels, the look-alikes and the x, which some fonts draw as a multiplication sign' do
      expect(described_class::SLUG_LETTERS & %w[a e i o u 0 1 l x]).to be_empty
    end

    it 'can be chosen, and is kept in small letters' do
      expect(create(:short_link, account: account, slug: '  Promo-2027 ').slug).to eq('promo-2027')
    end

    it 'refuses a chosen ending that is too short, too long or with other characters' do
      ['ab', 'a' * 51, '-promo', 'promo-', 'pro mo', 'promoção', 'a/b', 'a.b', '_ab'].each do |slug|
        expect(errors_of(build_link(slug: slug), :slug)).to eq([text(:slug_invalid)]), slug
      end
      ['abc', 'a' * 50, 'a-b', 'a_b', '2027'].each { |slug| expect(build_link(slug: slug)).to be_valid, slug }
    end

    it 'refuses the names the address needs for itself' do
      %w[api app robots admin health].each { |slug| expect(errors_of(build_link(slug: slug), :slug)).to eq([text(:slug_reserved)]), slug }
    end

    it 'is one in the whole installation, whatever the account' do
      create(:short_link, account: other_account, slug: 'promo')

      expect(errors_of(build_link(slug: 'PROMO'), :slug)).to eq([text(:slug_taken)])
      expect { build_link(slug: 'promo').save!(validate: false) }.to raise_error(ActiveRecord::RecordNotUnique)
    end

    it 'never changes' do
      link = create(:short_link, account: account, slug: 'promo')

      expect(link.update(slug: 'other')).to be(false)
      expect(link.errors[:slug]).to eq([text(:slug_fixed)])
      expect(link.reload.slug).to eq('promo')
    end

    it 'stays taken after the link is deleted, except for the account that had it' do
      create(:short_link, account: account, slug: 'promo').destroy!

      expect(ShortLinkRetiredSlug.where(slug: 'promo', account_id: account.id)).to exist
      expect(errors_of(build(:short_link, account: other_account, slug: 'promo'), :slug)).to eq([text(:slug_taken)])

      again = create(:short_link, account: account, slug: 'promo')
      expect(again).to be_persisted
      expect(ShortLinkRetiredSlug.where(slug: 'promo')).not_to exist
    end

    it 'does not give at random an ending that is in use or that was of a deleted link' do
      stub_const('ShortLink::SLUG_LETTERS', %w[b])
      link = create(:short_link, account: account)

      expect(link.slug).to eq('bbbbbbb')
      expect { described_class.random_slug }.to raise_error(ActiveRecord::RecordNotUnique)

      link.destroy!
      expect { create(:short_link, account: account) }.to raise_error(ActiveRecord::RecordNotUnique)
      expect(create(:short_link, account: account, slug: 'bbbbbbb')).to be_persisted
    end

    it 'stays taken when the whole account leaves' do
      create(:short_link, account: account, slug: 'promo')
      create(:short_link, account: account, slug: 'natal')

      expect { account.destroy! }
        .to change(described_class, :count).by(-2).and have_enqueued_job(ShortLinks::ForgetClicksJob).with('account_id', account.id)

      expect(ShortLinkRetiredSlug.where(account_id: account.id).pluck(:slug)).to contain_exactly('promo', 'natal')
      expect(errors_of(build(:short_link, account: other_account, slug: 'promo'), :slug)).to eq([text(:slug_taken)])
    end
  end

  # The rules of an address have their own tests, with ShortLinks::Destination.
  describe 'the destination' do
    it 'is kept as a browser sends it, with https:// when no protocol was typed' do
      link = create(:short_link, account: account, destination_url: ' Shop.Example.com/promoção de verão?q=olá mundo&file=a%2Fb ')

      expect(link.destination_url).to eq('https://shop.example.com/promo%C3%A7%C3%A3o%20de%20ver%C3%A3o?q=ol%C3%A1%20mundo&file=a%2Fb')
    end

    it 'is an address of the web that every browser reads the same way, and nothing else' do
      ['javascript:alert(1)', 'ftp://files.example.com/a', 'https://user:secret@shop.example.com', 'https://intranet/page',
       'https://shop.example.com\\@evil.example/', "https://shop.example.com/a?b=\u0000c", 'https://[::1'].each do |url|
        expect(errors_of(build_link(destination_url: url), :destination_url)).to eq([text(:destination_invalid)]), url
      end
      ['https://shop.example.com', 'http://203.0.113.10:8080/a', 'sub.shop.example.com/a/b?c=d&e=f#g'].each do |url|
        expect(build_link(destination_url: url)).to be_valid, url
      end
    end

    it 'is required and has a limit of size' do
      expect(errors_of(build_link(destination_url: '  '), :destination_url)).to eq([text(:destination_blank)])
      expect(errors_of(build_link(destination_url: "https://shop.example.com/#{'a' * 2_100}"), :destination_url))
        .to eq([text(:destination_long, max: 2_048)])
      expect(build_link(destination_url: "https://shop.example.com/#{'a' * 2_023}")).to be_valid
    end

    it 'has its size counted as it is kept' do
      ["https://shop.example.com/#{'a' * 2_024}", "https://shop.example.com/#{'ã' * 400}", "shop.example.com/#{'ã' * 3_000}"].each do |url|
        expect(errors_of(build_link(destination_url: url), :destination_url)).to eq([text(:destination_long, max: 2_048)]), url.first(40)
      end
    end

    it 'cannot be the address of the links themselves' do
      ['https://go.example.com/other', 'http://GO.example.com', 'go.example.com/x', 'https://go%2eexample.com/x', 'https://GO.example.com./x',
       'https://ｇｏ.example.com/x', 'https://go.example.com:8443/x'].each do |url|
        expect(errors_of(build_link(destination_url: url), :destination_url)).to eq([text(:destination_own)]), url
      end
    end
  end

  describe 'the name and the campaign' do
    it 'keeps the name tidy and within the limit' do
      expect(create(:short_link, account: account, title: "  Summer \n sale  ").title).to eq('Summer sale')
      expect(create(:short_link, account: account, title: '   ').title).to be_nil
      expect(errors_of(build_link(title: 'a' * 121), :title)).to eq([text(:title_long, max: 120)])
    end

    it 'takes out of the name what is not text, which the database would not keep' do
      expect(create(:short_link, account: account, title: "Summer\u0000\tsale\u0007").title).to eq('Summer sale')
      expect(create(:short_link, account: account, title: "\u0000").title).to be_nil
      expect(errors_of(build_link(title: "a\u0000" * 700), :title)).to eq([text(:title_long, max: 120)])
    end

    it 'is named by its name, or by its ending when it has none' do
      expect(build_link(title: 'Summer sale', slug: 'summer').label).to eq('Summer sale')
      expect(create(:short_link, account: account, slug: 'summer').label).to eq('summer')
    end

    it 'writes the campaign fields as the analytics tools read them' do
      link = create(:short_link, account: account, utm_source: ' Instagram ', utm_medium: 'Redes Sociais', utm_campaign: 'Promoção de  Verão 2027!',
                                 utm_term: '', utm_content: 'banner_1.a')

      expect(link).to have_attributes(utm_source: 'instagram', utm_medium: 'redes-sociais', utm_campaign: 'promocao-de-verao-2027', utm_term: nil,
                                      utm_content: 'banner_1.a')
      expect(link.tags).to eq('utm_source' => 'instagram', 'utm_medium' => 'redes-sociais', 'utm_campaign' => 'promocao-de-verao-2027',
                              'utm_content' => 'banner_1.a')
      expect(errors_of(build_link(utm_campaign: 'a' * 101), :utm_campaign)).to eq([text(:tag_long, max: 100)])
      expect(errors_of(build_link(utm_campaign: "a\u0000" * 600), :utm_campaign)).to eq([text(:tag_long, max: 100)])
      expect(create(:short_link, account: account, utm_campaign: "Ver\u00E3o\u0000 2027").utm_campaign).to eq('verao-2027')
    end
  end

  describe 'the validity' do
    it 'reads a date in ISO 8601, or nothing' do
      expect(build_link(expires_at: '2031-05-20T18:30:00-03:00').expires_at).to eq(Time.utc(2031, 5, 20, 21, 30))
      expect(build_link(expires_at: ' 2031-05-20T21:30:00.000Z ').expires_at).to eq(Time.utc(2031, 5, 20, 21, 30))
      expect(build_link(expires_at: '').expires_at).to be_nil
      expect(build_link(expires_at: nil)).to be_valid
      expect(build_link(expires_at: 2.days.from_now)).to be_valid
    end

    it 'refuses what is not a date instead of guessing one' do
      ['tomorrow', '31/12/2031', '2031-13-45T00:00:00Z', '1', 1_900_000_000, true].each do |value|
        link = build_link(expires_at: value)

        expect(errors_of(link, :expires_at)).to eq([text(:expires_invalid)]), value.inspect
        expect(link.expires_at).to be_nil
      end
    end

    it 'refuses a year that no calendar has' do
      %w[99999-01-01T00:00:00Z 10000-01-01T00:00:00Z 0000-01-01T00:00:00Z -0001-01-01T00:00:00Z].each do |value|
        expect(errors_of(build_link(expires_at: value), :expires_at)).to eq([text(:expires_invalid)]), value
      end
      expect(build_link(expires_at: '9999-12-31T23:59:59Z')).to be_valid
    end

    it 'needs to be ahead when it is set, and can stay behind after it passed' do
      expect(errors_of(build_link(expires_at: 1.minute.ago), :expires_at)).to eq([text(:expires_past)])

      link = create(:short_link, account: account, expires_at: 1.hour.from_now)
      travel_to(2.hours.from_now) do
        expect(link.update(title: 'Renamed after it expired')).to be(true)
        expect(link.update(expires_at: 1.minute.ago)).to be(false)
        expect(link.update(expires_at: nil)).to be(true)
      end
    end
  end

  describe 'the limit of clicks' do
    it 'reads a whole number, or nothing' do
      { 100 => 100, ' 250 ' => 250, '007' => 7, 40.0 => 40, 1 => 1, 1_000_000_000 => 1_000_000_000, '1000000000' => 1_000_000_000,
        '' => nil, ' ' => nil, nil => nil }.each do |value, read|
        link = build_link(max_clicks: value)

        expect(link.max_clicks).to eq(read), value.inspect
        expect(link).to be_valid, value.inspect
      end
    end

    it 'refuses what is not a whole number within the limits instead of guessing one' do
      [0, -1, '0', '-5', '+5', '1.5', 2.5, '1e3', 'ten', '1 000', '1,000', '12abc', '٣', true, false, :ten, 1_000_000_001, '1000000001', 10**30,
       '9' * 40, 1e30, Float::INFINITY, Float::NAN, [5], { a: 5 }].each do |value|
        link = build_link(max_clicks: value)

        expect(errors_of(link, :max_clicks)).to eq([text(:max_clicks_invalid)]), value.inspect
        expect(link.max_clicks).to be_nil
      end
    end

    it 'forgets what was refused when the link is read again, the date as well as the limit' do
      link = create(:short_link, account: account, max_clicks: 10, expires_at: 1.day.from_now)

      expect(link.update(max_clicks: 'ten', expires_at: 'tomorrow')).to be(false)
      expect(link.update(title: 'Still refused: the link would lose its limit and its date')).to be(false)
      expect(link.reload.update(title: 'Read again')).to be(true)
      expect(link.reload).to have_attributes(title: 'Read again', max_clicks: 10, expires_at: be_present)
    end

    it 'tells its largest value in the text of the refusal, as each language writes it' do
      expect(described_class::MAX_CLICKS).to eq(1_000_000_000)
      expect(text(:max_clicks_invalid)).to include('from 1 to 1,000,000,000.')
      expect(I18n.t('short_links.errors.max_clicks_invalid', locale: :pt_BR)).to include('de 1 a 1.000.000.000.')
    end

    it 'needs to be above the clicks the link already has when it is set' do
      link = create(:short_link, account: account, clicks_count: 3)

      [3, 2, 1].each do |limit|
        expect(link.update(max_clicks: limit)).to be(false), limit.to_s
        expect(link.errors[:max_clicks]).to eq([text(:max_clicks_reached)]), limit.to_s
      end
      expect(link.reload.max_clicks).to be_nil
      expect(link.update(max_clicks: 4)).to be(true)
      expect(link.state).to eq('on')
    end

    it 'can stay behind after it was reached, and opens the link again when it is raised or taken away' do
      link = create(:short_link, account: account, max_clicks: 3)
      3.times { described_class.take_click(link.id) }
      link.reload

      expect(link.update(title: 'Renamed after its last click', max_clicks: '3')).to be(true)
      expect(link.state).to eq('limit_reached')
      expect(link.update(max_clicks: 2)).to be(false)
      expect(link.update(max_clicks: 4)).to be(true)
      expect(link.state).to eq('on')
      expect(link.update(max_clicks: nil)).to be(true)
      expect(link.reload).to have_attributes(max_clicks: nil, clicks_count: 3, state: 'on')
    end

    it 'counts a click in one command that also checks the limit, so that two openings at once never take the same click' do
      link = create(:short_link, account: account, max_clicks: 2)
      noon = Time.utc(2031, 5, 20, 12)
      one_command = /\AUPDATE "short_links" SET clicks_count = clicks_count \+ 1, .+ AND \(max_clicks IS NULL OR clicks_count < max_clicks\)\z/
      commands = []
      listener = ->(*, payload) { commands << payload[:sql] unless payload[:name] == 'SCHEMA' }

      taken = ActiveSupport::Notifications.subscribed(listener, 'sql.active_record') do
        [noon, noon + 1.minute, noon + 2.minutes].map { |moment| described_class.take_click(link.id, moment) }
      end

      expect(taken).to eq([true, true, false])
      expect(link.reload).to have_attributes(clicks_count: 2, last_clicked_at: noon + 1.minute, state: 'limit_reached')
      expect(commands.size).to eq(3)
      expect(commands).to all(match(one_command))
    end

    it 'has no end of clicks without a limit, and takes none of a link that is not there' do
      link = create(:short_link, account: account)

      expect(Array.new(3) { described_class.take_click(link.id) }).to eq([true, true, true])
      expect(link.reload.clicks_count).to eq(3)
      expect(described_class.take_click(0)).to be(false)
    end
  end

  describe 'the state' do
    let(:link) { create(:short_link, account: account) }

    it 'is on, off, expired or with its limit of clicks reached' do
      expect(link).to have_attributes(state: 'on', open?: true)

      link.update!(max_clicks: 2)
      link.update_columns(clicks_count: 1) # rubocop:disable Rails/SkipsModelValidations
      expect(link).to have_attributes(state: 'on', limit_reached?: false, open?: true)

      link.update_columns(clicks_count: 2) # rubocop:disable Rails/SkipsModelValidations
      expect(link).to have_attributes(state: 'limit_reached', limit_reached?: true, open?: false)

      link.update!(expires_at: 1.hour.from_now)
      travel_to(2.hours.from_now) { expect(link).to have_attributes(state: 'expired', expired?: true, open?: false) }

      link.update!(active: false)
      expect(link).to have_attributes(state: 'off', open?: false)
    end

    it 'is one of the states the list filters by' do
      expect(described_class::STATES).to eq(%w[on off expired limit_reached])
    end

    it 'does not open while the account is suspended' do
      account.update!(status: :suspended)

      expect(link.reload).to have_attributes(state: 'on', open?: false)
    end

    it 'is either on or off, never something else' do
      [nil, ''].each { |value| expect(errors_of(build_link(active: value), :active)).to eq([text(:active_invalid)]), value.inspect }
      expect(build_link(active: 'false')).to have_attributes(active: false, valid?: true)
    end

    it 'does not open when the address of the links became the one of its destination' do
      link

      with_modified_env(SHORT_LINKS_DOMAIN: 'shop.example.com') { expect(link).to have_attributes(state: 'on', open?: false) }
      expect(link).to have_attributes(open?: true)
    end

    context 'with a link on, one off and one that expires' do
      let!(:on) { create(:short_link, account: account, title: 'Summer 100% sale', clicks_count: 5) }
      let!(:off) { create(:short_link, account: account, active: false, destination_url: 'https://shop.example.com/winter', clicks_count: 9) }
      let!(:expired) { create(:short_link, account: account, slug: 'old-one', expires_at: 1.hour.from_now) }

      it 'is found by state' do
        travel_to(2.hours.from_now) do
          expect(described_class.in_state('on')).to contain_exactly(on)
          expect(described_class.in_state('off')).to contain_exactly(off)
          expect(described_class.in_state('expired')).to contain_exactly(expired)
          expect(described_class.in_state('anything')).to contain_exactly(on, off, expired)
        end
      end

      it 'is in one state only: a link turned off or expired is not told by its limit of clicks' do
        [on, off, expired].each { |link| link.update_columns(max_clicks: 5, clicks_count: 5) } # rubocop:disable Rails/SkipsModelValidations
        below = create(:short_link, account: account, max_clicks: 5)
        past = create(:short_link, account: account, max_clicks: 5)
        below.update_columns(clicks_count: 4) # rubocop:disable Rails/SkipsModelValidations
        past.update_columns(clicks_count: 9) # rubocop:disable Rails/SkipsModelValidations

        travel_to(2.hours.from_now) do
          expect(described_class.in_state('on')).to contain_exactly(below)
          expect(described_class.in_state('limit_reached')).to contain_exactly(on, past)
          expect(described_class.in_state('off')).to contain_exactly(off)
          expect(described_class.in_state('expired')).to contain_exactly(expired)
          described_class.find_each do |link|
            expect(described_class.in_state(link.state)).to match_array(described_class.select { |other| other.state == link.state })
          end
        end
      end

      it 'is found by text, and comes in order' do
        expect(described_class.matching('100% S')).to contain_exactly(on)
        expect(described_class.matching('WINTER')).to contain_exactly(off)
        expect(described_class.matching('old-')).to contain_exactly(expired)
        expect(described_class.matching('%')).to contain_exactly(on)
        expect(described_class.matching("WIN\u0000TER ")).to contain_exactly(off)
        expect(described_class.most_clicked_first.to_a).to eq([off, on, expired])
        expect(described_class.recent_first.to_a).to eq([expired, off, on])
      end
    end
  end

  describe 'where it takes' do
    it 'is the destination as it was saved when there is nothing to add' do
      link = build_link(destination_url: 'https://shop.example.com/a?b=1&c=%20x#top')

      expect(link.target_url).to eq('https://shop.example.com/a?b=1&c=%20x#top')
      expect(link.target_url('next' => 'https://evil.example', 'utm_source' => 'other')).to eq('https://shop.example.com/a?b=1&c=%20x#top')
    end

    it 'adds the campaign of the link, in the place of the one the destination had' do
      link = create(:short_link, account: account, destination_url: 'https://shop.example.com/a?utm_source=old&b=1&utm_campaign=old#top',
                                 utm_source: 'newsletter', utm_campaign: 'summer')

      expect(link.target_url).to eq('https://shop.example.com/a?b=1&utm_source=newsletter&utm_campaign=summer#top')
    end

    it 'passes on the click id of the ad platform, and only a well formed one' do
      link = build_link(destination_url: 'https://shop.example.com/a')

      expect(link.target_url('gclid' => 'Cj0_abc-1.2~x', 'fbclid' => 'IwAR0')).to eq('https://shop.example.com/a?fbclid=IwAR0&gclid=Cj0_abc-1.2~x')
      expect(link.target_url('gclid' => 'a b', 'fbclid' => %w[a b], 'msclkid' => 'x' * 513, 'ttclid' => 'a&b=c')).to eq('https://shop.example.com/a')
    end
  end

  describe 'the limit of the account' do
    it 'refuses a new link when the account has too many' do
      stub_const('ShortLink::MAX_PER_ACCOUNT', 2)
      create_list(:short_link, 2, account: account)

      expect(errors_of(build_link, :base)).to eq([text(:too_many, max: 2)])
      expect(build(:short_link, account: other_account)).to be_valid
    end
  end

  describe 'the activity log' do
    let(:user) { create(:user, account: account) }

    def told(&)
      AuditLogs::Recorder.with_actor(user, '203.0.113.9', &)
      Audited::Audit.where(auditable_type: 'ShortLink').order(:id).map { |audit| [audit.action, audit.audited_changes] }
    end

    it 'tells who created, changed and deleted a link, and not the clicks' do
      link = nil
      rows = told do
        link = create(:short_link, account: account, title: 'Summer sale')
        link.update!(destination_url: 'https://shop.example.com/other', active: false, max_clicks: 50)
        ShortLinkClick.record(link, instance_double(ShortLinks::Visit, counts?: true, referrer_host: nil, device: 'mobile'))
        link.reload.destroy!
      end

      expect(rows.map(&:first)).to eq(%w[create update destroy])
      expect(rows.second.last['fields']).to contain_exactly('destination_url', 'active', 'max_clicks')
      expect(rows.to_s).to include('Summer sale')
    end
  end
end

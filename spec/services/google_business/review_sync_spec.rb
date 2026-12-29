require 'rails_helper'

RSpec.describe GoogleBusiness::ReviewSync, :google_ads, :google_business do
  let(:connection) { create(:google_business_connection, :connected) }
  let(:profile) { create(:google_business_profile, google_business_connection: connection, location_name: 'locations/10', title: 'Padaria') }
  let(:reviews_url) { "#{GoogleBusinessHelpers::REVIEWS}/accounts/1/locations/10/reviews" }
  let(:reviews) { profile.reviews.order(:external_id) }

  before do
    google_app
    stub_google_token
    profile
    create(:user, account: connection.account, role: :agent)
  end

  def sync(**)
    described_class.new(connection.reload, **).perform
  end

  # The profile was read before: from now on, a negative review is news.
  def read_before
    profile.update!(reviews_synced_at: 15.minutes.ago, reviews_full_sync_at: 1.hour.ago)
  end

  def have_told(data)
    have_enqueued_job(ActionCableBroadcastJob).with(kind_of(Array), 'google_business_reviews.updated', { account_id: connection.account_id, **data })
  end

  it 'saves what Google shows of each review, without the photo of the person' do
    reply = { comment: 'Obrigado', updateTime: '2026-12-01T10:00:00Z', reviewReplyState: 'REJECTED', policyViolation: 'PROFANITY' }
    stub_google_reviews('locations/10', [google_review('a', stars: 'TWO', reply: reply),
                                         google_review('b', stars: 'STAR_RATING_UNSPECIFIED', comment: nil,
                                                            reviewer: { displayName: 'A Google user', isAnonymous: true })], averageRating: 4.25)
    sync

    expect(reviews.first).to have_attributes(rating: 2, comment: 'Texto a', reviewer_name: 'Pessoa Fictícia', reply_text: 'Obrigado',
                                             reply_state: 'rejected', reply_violation: 'PROFANITY', awaiting_reply?: true)
    expect(reviews.last).to have_attributes(rating: nil, comment: nil, reviewer_name: nil, reply_text: nil, awaiting_reply?: true)
    expect(profile.reload).to have_attributes(average_rating: 4.25, total_review_count: 2, reviews_error: nil)
    expect(reviews.first.attributes.to_s).not_to include('example.com')
  end

  it 'reads every page the first time, and later stops at the first page without news' do
    stub_google_reviews('locations/10', [google_review('a')], next_page: 'p2')
    second = stub_google_reviews('locations/10', [google_review('b')], page_token: 'p2')
    sync
    expect(reviews.pluck(:external_id)).to eq(%w[a b])

    travel 1.minute
    stub_google_reviews('locations/10', [google_review('a', at: 2.hours.ago)], next_page: 'p2')
    2.times { sync }
    # Once in the first reading and once because the first page had a change.
    expect(second).to have_been_requested.twice

    sync(full: true)
    travel 21.hours
    sync
    expect(second).to have_been_requested.times(4)
  end

  it 'forgets a review that left Google, but not for one reading without it' do
    stub_google_reviews('locations/10', [google_review('a'), google_review('b')])
    sync
    stub_google_reviews('locations/10', [google_review('a')])

    travel 1.day
    sync
    expect(reviews.pluck(:external_id)).to eq(%w[a b])

    travel 1.day
    sync
    expect(reviews.pluck(:external_id)).to eq(%w[a])
  end

  it 'keeps the answer written from here while Google was preparing an older page' do
    review = create(:google_business_review, :replied, google_business_profile: profile, external_id: 'a', synced_at: 1.minute.from_now)
    stub_google_reviews('locations/10', [google_review('a')])
    sync

    expect(review.reload.reply_text).to eq('Obrigado!')
  end

  describe 'a page that Google was preparing' do
    let!(:review) { create(:google_business_review, google_business_profile: profile, external_id: 'a', comment: 'Texto a', rating: 5) }
    let(:review_url) { "#{reviews_url}/a" }
    let(:sent) { stub_request(:put, "#{review_url}/reply").to_return(body: '{}') }

    def answer_from_here
      person = create(:user, account: connection.account)
      GoogleBusiness::ReviewReply.new(GoogleBusinessReview.find(review.id), user: person, version: review.version).publish('Daqui')
    end

    # The old page arrives in the middle of what the block does.
    def old_page_arrives_after
      page = { reviews: [google_review('a')], totalReviewCount: 1 }.to_json
      stub_request(:get, reviews_url).with(query: hash_including({})).to_return do
        yield
        { body: page }
      end
      sync
    end

    before { sent }

    it 'does not hide the answer of the owner from the check before sending' do
      stub_request(:get, review_url).to_return(body: google_review('a', reply: { comment: 'Do dono' }).to_json)
      # Read again before the page is saved, compared after it.
      old_page_arrives_after do
        GoogleBusiness::RefreshReviewJob.perform_now(review.id)
      end

      expect(review.reload.reply_text).to eq('Do dono')
      expect { answer_from_here }.to raise_error(GoogleBusiness::Error, I18n.t('google_business.errors.already_replied'))
      expect(sent).not_to have_been_requested
    end

    it 'is saved during the check, and the owner still wins' do
      page = { reviews: [google_review('a')], totalReviewCount: 1 }.to_json
      refusal = nil
      stub_request(:get, review_url).to_return do
        # The page asked for before this check is saved while Google answers it.
        Fiber.yield
        { body: google_review('a', reply: { comment: 'Do dono' }).to_json }
      end
      answering = Fiber.new do
        answer_from_here
      rescue GoogleBusiness::Error => e
        refusal = e.reason
      end
      stub_request(:get, reviews_url).with(query: hash_including({})).to_return do
        answering.resume
        { body: page }
      end
      sync
      answering.resume

      expect(refusal).to eq(:review_changed)
      expect(sent).not_to have_been_requested
      expect(review.reload.reply_text).to eq('Do dono')
    end

    it 'does not take away the answer sent from here' do
      stub_request(:get, review_url).to_return(body: google_review('a').to_json)
      old_page_arrives_after { answer_from_here }

      expect(sent).to have_been_requested.once
      expect(review.reload).to have_attributes(reply_text: 'Daqui', replied_by: be_present, awaiting_reply?: false)
    end
  end

  it 'forgets who answered when the answer changes on Google' do
    person = create(:user, account: connection.account)
    review = create(:google_business_review, :replied, google_business_profile: profile, external_id: 'a', replied_by: person)
    stub_google_reviews('locations/10', [google_review('a', reply: { comment: 'Obrigado!' })])
    sync
    expect(review.reload).to have_attributes(replied_by: person, reply_state: 'approved')

    stub_google_reviews('locations/10', [google_review('a', reply: { comment: 'Outro texto' })])
    sync
    expect(review.reload).to have_attributes(replied_by: nil, reply_text: 'Outro texto', reply_state: nil)
  end

  describe 'the notice of a negative review' do
    it 'is not given for what was already there when the profile was chosen' do
      stub_google_reviews('locations/10', [google_review('a', stars: 'ONE')])
      expect { sync }.to have_told({})
    end

    it 'is given once for the new ones that wait for an answer' do
      read_before
      stub_google_reviews('locations/10', [google_review('a', stars: 'ONE'), google_review('b', stars: 'THREE', at: 2.hours.ago), google_review('c'),
                                           google_review('d', stars: 'ONE', reply: { comment: 'Já respondida' }),
                                           google_review('e', stars: 'ONE', at: 40.days.ago)])

      expect { sync }.to have_told(negative: { count: 2, rating: 1, profile_title: 'Padaria' })
      expect { sync }.not_to have_enqueued_job(ActionCableBroadcastJob)
    end

    it 'is given when somebody lowers the rating' do
      read_before
      create(:google_business_review, google_business_profile: profile, external_id: 'a', rating: 5)
      stub_google_reviews('locations/10', [google_review('a', stars: 'THREE')])

      expect { sync }.to have_told(negative: { count: 1, rating: 3, profile_title: 'Padaria' })
    end
  end

  describe 'what goes wrong' do
    let!(:other) { create(:google_business_profile, google_business_connection: connection, location_name: 'locations/11') }

    before { stub_google_reviews('locations/11', [google_review('z')]) }

    it 'goes on with the other profiles when Google refuses one' do
      [403, 404, 400].each do |status|
        stub_request(:get, reviews_url).with(query: hash_including({})).to_return(status: status, body: '{}')
        sync
        expect(profile.reload.reviews_error).to eq(I18n.t('google_business.errors.reviews_denied'))
      end
      expect(other.reviews.count).to eq(1)
      expect(other.reload.reviews_error).to be_nil
    end

    it 'names the API that is not enabled, in every profile' do
      stub_request(:get, /mybusiness\.googleapis/).to_return(status: 403, body: google_business_refusal(reason: 'SERVICE_DISABLED'))
      sync

      expect([profile, other].map { |item| item.reload.reviews_error }).to all(include('Google My Business API'))
      expect(a_request(:get, /mybusiness\.googleapis/)).to have_been_made.once
    end

    it 'asks to connect again when Google refuses the login, and then stops asking Google' do
      stub_google_token(status: 400, body: { error: 'invalid_grant' })
      2.times { sync }

      expect(connection.reload.token_status).to eq('invalid')
      expect(a_request(:post, GoogleBusiness::Client::TOKEN_URL)).to have_been_made.once
    end

    it 'reads everything again after an error' do
      read_before
      profile.update!(reviews_error: 'x')
      stub_google_reviews('locations/10', [], next_page: 'p2')
      second = stub_google_reviews('locations/10', [google_review('b')], page_token: 'p2')
      sync

      expect(second).to have_been_requested
      expect(profile.reload.reviews_error).to be_nil
    end
  end

  it 'learns which Google account an old login is, and reads the reviews even when Google does not say' do
    connection.update!(google_account_name: nil)
    stub_google_reviews('locations/10', [google_review('a')])
    stub_request(:get, GoogleBusinessHelpers::ACCOUNTS).with(query: hash_including({})).to_return(status: 500)
    sync
    expect(reviews.count).to eq(1)

    stub_google_business({}, owner: 'accounts/5')
    sync
    expect(connection.reload.google_account_name).to eq('accounts/5')
  end

  describe 'after a new login' do
    before { connection.renew!('fake-other-token', nil, {}) }

    it 'reads nothing before Google says which profiles it reaches' do
      stub_request(:get, GoogleBusinessHelpers::ACCOUNTS).with(query: hash_including({})).to_return(status: 500)
      sync

      expect(a_request(:get, /mybusiness\.googleapis/)).not_to have_been_made
    end

    it 'does not read a profile that the login does not reach' do
      stub_google_business('accounts/7' => [])
      sync

      expect(profile.reload.lost_at).to be_present
      expect(a_request(:get, /mybusiness\.googleapis/)).not_to have_been_made
    end
  end
end

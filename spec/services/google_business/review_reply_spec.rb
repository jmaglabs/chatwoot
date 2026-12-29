require 'rails_helper'

# Google is always simulated: no answer goes to a real review.
RSpec.describe GoogleBusiness::ReviewReply, :google_ads, :google_business do
  let(:connection) { create(:google_business_connection, :connected) }
  let(:profile) { create(:google_business_profile, google_business_connection: connection, location_name: 'locations/10', title: 'Padaria') }
  let(:review) { create(:google_business_review, google_business_profile: profile, external_id: 'a', comment: 'Texto a', rating: 1) }
  let(:user) { create(:user, account: connection.account) }
  let(:review_url) { "#{GoogleBusinessHelpers::REVIEWS}/accounts/1/locations/10/reviews/a" }
  let(:service) { described_class.new(review, user: user, version: review.version) }

  before do
    google_app
    stub_google_token
    google_has
  end

  def google_has(reply: nil, stars: 'ONE', **)
    stub_request(:get, review_url).to_return(body: google_review('a', stars: stars, reply: reply, **).to_json)
  end

  def google_takes(method = :put, **answer)
    stub_request(method, "#{review_url}/reply").to_return(body: answer.to_json)
  end

  def refusal_of
    yield
    nil
  rescue GoogleBusiness::Error => e
    e.reason
  end

  def events
    GoogleBusinessReviewEvent.order(:id).map { |event| [event.kind, event.confirmed, event.user_id, event.profile_title] }
  end

  it 'publishes the answer once and notes who did it, without the text' do
    sent = google_takes(comment: 'Obrigado', reviewReplyState: 'PENDING')
    service.publish(' Obrigado ')

    expect(sent.with(body: { comment: 'Obrigado' }.to_json)).to have_been_requested.once
    expect(review.reload).to have_attributes(reply_text: 'Obrigado', reply_state: 'pending', replied_by: user, awaiting_reply?: false)
    expect(events).to eq([['replied', true, user.id, 'Padaria']])
    expect(GoogleBusinessReviewEvent.last.attributes.to_s).not_to match(/Obrigado|Pessoa Fictícia/)
  end

  it 'sends no null character, which the database does not take' do
    sent = google_takes
    service.publish("Obri\u0000gado")

    expect(sent.with(body: { comment: 'Obrigado' }.to_json)).to have_been_requested.once
    expect(review.reload.reply_text).to eq('Obrigado')
  end

  it 'never writes over what changed on Google since the screen was opened' do
    sent = google_takes
    google_has(reply: { comment: 'Alguém respondeu pelo Google' })
    expect(refusal_of { service.publish('Oi') }).to eq(:review_changed)
    expect(review.reload.reply_text).to eq('Alguém respondeu pelo Google')
    expect(refusal_of { described_class.new(review, user: user, version: review.version).publish('Oi') }).to eq(:already_replied)

    google_has(stars: 'FIVE')
    expect(refusal_of { described_class.new(review, user: user, version: review.version).publish('Oi') }).to eq(:review_changed)

    expect(sent).not_to have_been_requested
    expect(events).to be_empty
  end

  it 'compares with what Google just said when another reading saved the review in the meantime' do
    sent = google_takes
    google_has(reply: { comment: 'Alguém respondeu pelo Google' })
    # A page read a little later is already saved: the recorder keeps it.
    review.update!(synced_at: 1.minute.from_now)

    expect(refusal_of { service.publish('Oi') }).to eq(:review_changed)
    expect(sent).not_to have_been_requested
  end

  describe 'with something the AI wrote' do
    let!(:suggestion) { create(:google_business_review_suggestion, google_business_review: review, text: 'Da IA') }

    it 'publishes what the person approved, edited or not' do
      google_takes
      service.publish('Da IA, com um ajuste', as: 'approved')

      expect(suggestion.reload).to have_attributes(status: 'published', text: 'Da IA, com um ajuste')
      expect(review.reload).to have_attributes(reply_text: 'Da IA, com um ajuste', replied_by: user, replied_by_ai: false)
      expect(events).to eq([['approved', true, user.id, 'Padaria']])
    end

    it 'sends nothing that somebody already refused' do
      sent = google_takes
      expect(suggestion.refuse!(user)).to be(true)
      expect(suggestion.refuse!(user)).to be(false)

      expect(refusal_of { service.publish('Da IA', as: 'approved') }).to eq(:suggestion_decided)
      expect(sent).not_to have_been_requested
      expect(events).to eq([['refused', true, user.id, 'Padaria']])
    end

    # In the middle of the PUT the suggestion is saved as unconfirmed.
    %w[approved ai_replied].each do |kind|
      it "cannot be refused while it is being sent (#{kind}), whatever Google says" do
        author = user if kind == 'approved'
        during = []
        { 400 => ['waiting', :review_refused, []], 503 => ['unconfirmed', :reply_unconfirmed, [[kind, false, author&.id, 'Padaria']]],
          200 => ['published', nil, [[kind, true, author&.id, 'Padaria']]] }.each do |code, (status, reason, noted)|
          GoogleBusinessReviewEvent.delete_all
          stub_request(:put, "#{review_url}/reply").to_return do
            during << refusal_of { GoogleBusinessReviewSuggestion.find(suggestion.id).refuse!(create(:user, account: connection.account)) }
            { status: code, body: '{}' }
          end
          sending = described_class.new(review.reload, user: author, version: review.version)

          expect(refusal_of { sending.publish('Da IA', as: kind) }).to eq(reason)
          expect(suggestion.reload.status).to eq(status)
          expect(events).to eq(noted)
        end
        expect(during.tally).to eq(reply_busy: 3)
      end
    end

    it 'can be put aside after Google did not confirm it' do
      stub_request(:put, "#{review_url}/reply").to_return(status: 503)
      expect(refusal_of { service.publish('Da IA', as: 'approved') }).to eq(:reply_unconfirmed)

      expect(suggestion.reload.refuse!(user)).to be(true)
      expect(suggestion.reload.status).to eq('refused')
      expect(events.map(&:first)).to eq(%w[approved refused])
    end

    it 'stays as it was when Google says no, and to be checked when Google does not say' do
      stub_request(:put, "#{review_url}/reply").to_return(status: 400, body: '{}')
      expect(refusal_of { service.publish('Outro', as: 'approved') }).to eq(:review_refused)
      expect(suggestion.reload).to have_attributes(status: 'waiting', text: 'Da IA')

      stub_request(:put, "#{review_url}/reply").to_return(status: 503)
      expect(refusal_of { described_class.new(review.reload, user: user, version: review.version).publish('Outro', as: 'approved') })
        .to eq(:reply_unconfirmed)
      expect(suggestion.reload).to have_attributes(status: 'unconfirmed', text: 'Outro')
    end

    it 'forgets what was written for a review that the customer changed' do
      google_has(comment: 'Mudei de ideia')
      expect(refusal_of { service.publish('Da IA', as: 'approved') }).to eq(:review_changed)
      expect(suggestion.reload.status).to eq('outdated')
      expect(GoogleBusinessReview.without_suggestion).to contain_exactly(review)
    end
  end

  it 'takes a new answer in place of the one Google rejected' do
    review.update!(reply_text: 'Texto recusado', reply_state: 'rejected', reply_violation: 'PROFANITY')
    google_has(reply: { comment: 'Texto recusado' })
    google_takes
    service.publish('Outro texto')

    expect(review.reload).to have_attributes(reply_text: 'Outro texto', reply_state: nil, reply_violation: nil)
  end

  it 'edits and deletes an answer that exists' do
    google_takes
    google_takes(:delete)
    expect(refusal_of { service.edit('Oi') }).to eq(:no_reply)
    expect(refusal_of { service.remove }).to eq(:no_reply)

    google_has(reply: { comment: 'Antiga' })
    review.update!(reply_text: 'Antiga')
    described_class.new(review, user: user, version: review.version).edit('Nova')
    expect(review.reload.reply_text).to eq('Nova')

    google_has(reply: { comment: 'Nova' })
    described_class.new(review, user: user, version: review.version).remove
    expect(review.reload).to have_attributes(reply_text: nil, replied_by: nil, replied_at: nil)
    expect(events.map(&:first)).to eq(%w[edited deleted])
  end

  it 'refuses an empty text and one over the limit in bytes before asking Google' do
    expect(refusal_of { service.publish(" \n") }).to eq(:reply_blank)
    expect(refusal_of { service.publish('ã' * 2049) }).to eq(:reply_too_long)
    expect(a_request(:any, /google/)).not_to have_been_made
  end

  describe 'without a sure answer of Google' do
    it 'reads again and takes it as published when it is there' do
      sent = stub_request(:put, "#{review_url}/reply").to_timeout
      stub_request(:get, review_url).to_return({ body: google_review('a', stars: 'ONE').to_json },
                                               { body: google_review('a', stars: 'ONE', reply: { comment: 'Oi' }).to_json })
      service.publish('Oi')

      expect(sent).to have_been_requested.once
      expect(review.reload.reply_text).to eq('Oi')
      expect(events.sole[1]).to be(true)
    end

    it 'says that it is not confirmed, never sends again and reads it again later' do
      sent = stub_request(:put, "#{review_url}/reply").to_return(status: 503)

      expect(refusal_of { service.publish('Oi') }).to eq(:reply_unconfirmed)
      expect(sent).to have_been_requested.once
      expect(review.reload.reply_text).to be_nil
      expect(events.sole[1]).to be(false)
      expect(GoogleBusiness::RefreshReviewJob).to have_been_enqueued.with(review.id)

      google_has(reply: { comment: 'Oi' })
      GoogleBusiness::RefreshReviewJob.perform_now(review.id)
      expect(review.reload.reply_text).to eq('Oi')
    end
  end

  it 'notes nothing when Google says no' do
    { 400 => :review_refused, 403 => :reviews_denied, 429 => :limit }.each do |status, reason|
      stub_request(:put, "#{review_url}/reply").to_return(status: status, body: '{}')
      expect(refusal_of { described_class.new(review.reload, user: user, version: review.version).publish('Oi') }).to eq(reason)
    end
    expect(events).to be_empty
    expect(review.reload.reply_text).to be_nil
  end

  it 'forgets a review that left Google' do
    stub_request(:get, review_url).to_return(status: 404, body: '{}')

    expect(refusal_of { service.publish('Oi') }).to eq(:review_gone)
    expect(GoogleBusinessReview.exists?(review.id)).to be(false)
  end

  it 'lets one person answer at a time' do
    Redis::LockManager.new.with_lock("GOOGLE_BUSINESS_REVIEW_REPLY::#{review.id}", 5.seconds) do
      expect(refusal_of { service.publish('Oi') }).to eq(:reply_busy)
    end
    expect(a_request(:any, /google/)).not_to have_been_made
  end

  it 'answers nothing with a new login before its profiles are checked, or with a refused one' do
    connection.renew!('fake-other-token', nil, {})
    expect(refusal_of { service.publish('Oi') }).to eq(:profiles_unchecked)

    connection.update!(profiles_checked_at: Time.current, token_status: 'invalid')
    expect(refusal_of { described_class.new(review.reload, user: user, version: review.version).publish('Oi') }).to eq(:token_required)
    expect(a_request(:any, /google/)).not_to have_been_made
  end
end

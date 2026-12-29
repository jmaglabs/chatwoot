require 'rails_helper'

# Google and the AI are always simulated: no answer goes to a real review, no provider is called.
RSpec.describe GoogleBusiness::SuggestRepliesJob, :google_ads, :google_business do
  include_context 'with CRM AI account key encryption'
  include ActiveJob::TestHelper

  let(:profile) { create(:google_business_profile, location_name: 'locations/10', title: 'Padaria') }
  let!(:sent) { stub_request(:put, %r{/reviews/\w+/reply}).to_return(body: '{}') }
  let(:account) { profile.account }
  let(:key) { create(:crm_ai_provider_key, account: account) }
  let(:main) { Crm::Ai::AccountProvider.new(account, provider: 'openai', model: 'gpt-6-luna', key: key) }
  let(:client) { instance_double(Crm::Ai::Client, blocked_reason: nil, provider: main) }

  before do
    google_app
    stub_google_token
    allow(Crm::Ai::Client).to receive(:new).and_return(client)
    ai_says
    travel_to(1.hour.ago) { profile.update!(ai_mode: 'auto') }
  end

  def ai_says(category: 'positive', reply: 'Obrigado!')
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: { category: category, reply: reply }.to_json, usage: nil))
  end

  def review_url(id)
    "#{GoogleBusinessHelpers::REVIEWS}/accounts/1/locations/10/reviews/#{id}"
  end

  # A review that Google has too.
  def review(id, rating: 5, at: 10.minutes.ago, reply: nil)
    stars = %w[ONE TWO THREE FOUR FIVE][rating - 1]
    stub_request(:get, review_url(id)).to_return(body: google_review(id, stars: stars, at: at, reply: reply).to_json)
    create(:google_business_review, google_business_profile: profile, external_id: id, rating: rating, comment: "Texto #{id}", reviewed_at: at)
  end

  def work
    described_class.perform_now(account.id)
  end

  it 'answers alone a good review that is only praise, once' do
    good = review('a')
    2.times { work }

    expect(client).to have_received(:chat).once
    expect(sent.with(body: { comment: 'Obrigado!' }.to_json)).to have_been_requested.once
    expect(good.reload).to have_attributes(reply_text: 'Obrigado!', replied_by: nil, replied_by_ai: true)
    expect(good.suggestion.status).to eq('published')
    expect(GoogleBusinessReviewEvent.sole).to have_attributes(kind: 'ai_replied', confirmed: true, user_id: nil)
  end

  it 'leaves a low rating for a person, whatever the AI says of it' do
    reviews = [review('a', rating: 1), review('b', rating: 3)]
    work

    expect(sent).not_to have_been_requested
    expect(reviews.map { |item| item.reload.suggestion.status }).to eq(%w[waiting waiting])
  end

  it 'leaves for a person a criticism, an intolerance, a question and an answer it cannot read' do
    { 'criticism' => 'waiting', 'intolerance' => 'waiting', 'question' => 'waiting', 'other' => 'failed' }.each do |category, status|
      ai_says(category: category)
      item = review(category)
      work
      expect(item.reload.suggestion.status).to eq(status)
    end
    expect(sent).not_to have_been_requested
  end

  it 'only suggests when the profile does not answer by itself, and does nothing when it is off' do
    travel_to(1.hour.ago) { profile.update!(ai_mode: 'suggest') }
    item = review('a')
    work
    expect(item.reload.suggestion.status).to eq('waiting')

    profile.update!(ai_mode: 'off')
    review('b')
    work
    expect(client).to have_received(:chat).once
    expect(sent).not_to have_been_requested
  end

  it 'does not touch the reviews from before the AI was turned on, nor answers alone an old one that changed' do
    review('a', at: 2.hours.ago)
    changed = review('b', at: 2.hours.ago)
    changed.update!(review_updated_at: 5.minutes.ago)
    work

    expect(GoogleBusinessReviewSuggestion.sole).to have_attributes(google_business_review_id: changed.id, status: 'waiting')
    expect(sent).not_to have_been_requested
  end

  it 'never writes over an answer given on Google in the meantime' do
    item = review('a')
    stub_request(:get, review_url('a')).to_return(body: google_review('a', reply: { comment: 'Resposta de outro sistema' }).to_json)
    work

    expect(sent).not_to have_been_requested
    expect(item.reload).to have_attributes(reply_text: 'Resposta de outro sistema', replied_by_ai: false)
    expect(GoogleBusinessReview.with_pending_suggestion).to be_empty
  end

  it 'leaves the answer to be checked, and never sends it again, when Google does not confirm it' do
    item = review('a')
    unsure = stub_request(:put, "#{review_url('a')}/reply").to_return(status: 503)
    2.times { work }

    expect(unsure).to have_been_requested.once
    expect(item.reload.suggestion).to have_attributes(status: 'unconfirmed', text: be_present)
    expect(GoogleBusinessReview.with_pending_suggestion).to contain_exactly(item)
  end

  it 'stops at the first refusal of the account and tries the same reviews later' do
    review('a')
    review('b')
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.failure('payment_required', usage: nil, refused: true))
    work
    expect(client).to have_received(:chat).once
    expect(GoogleBusinessReviewSuggestion.count).to eq(0)

    ai_says
    work
    expect(GoogleBusinessReviewSuggestion.pluck(:status)).to eq(%w[published published])
  end

  it 'does not ask while the AI is off, without a key or just refused' do
    review('a')
    allow(client).to receive(:blocked_reason).and_return(:provider_missing)
    work

    allow(client).to receive(:blocked_reason).and_return(nil)
    travel_to(1.hour.ago) { key.refused!('unauthorized') }
    work
    expect(client).not_to have_received(:chat)
    expect(GoogleBusiness::AiStatus.new(account).problem).to eq('unauthorized')

    travel_to(7.hours.ago) { key.refused!('unauthorized') }
    work
    expect(client).to have_received(:chat).once
  end

  it 'goes on in batches, each review once also when one of them fails' do
    stub_const("#{described_class}::BATCH", 2)
    5.times { |index| review("r#{index}") }
    good = Crm::Ai::Result.success(content: { category: 'positive', reply: 'Obrigado!' }.to_json, usage: nil)
    allow(client).to receive(:chat).and_return(good, Crm::Ai::Result.failure('timeout', usage: nil), good)
    perform_enqueued_jobs(only: described_class) { described_class.perform_later(account.id) }

    expect(client).to have_received(:chat).exactly(5).times
    expect(GoogleBusinessReviewSuggestion.group(:status).count).to eq('published' => 4, 'failed' => 1)
  end
end

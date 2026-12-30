require 'rails_helper'

# Every AI call is a stub: no provider is called, and nothing may go to Google.
RSpec.describe GoogleBusiness::PrepareSuggestionsJob do
  include_context 'with CRM AI account key encryption'
  include ActiveJob::TestHelper

  let(:profile) { create(:google_business_profile, ai_mode: 'auto') }
  let(:account) { profile.account }
  let(:key) { create(:crm_ai_provider_key, account: account) }
  let(:main) { Crm::Ai::AccountProvider.new(account, provider: 'openai', model: 'gpt-6-luna', key: key) }
  let(:client) { instance_double(Crm::Ai::Client, blocked_reason: nil, provider: main) }
  let(:good) { Crm::Ai::Result.success(content: { category: 'positive', reply: 'Obrigado!' }.to_json, usage: nil) }
  let(:backlog) { GoogleBusiness::SuggestionBacklog.new(account) }

  before do
    allow(Crm::Ai::Client).to receive(:new).and_return(client)
    allow(client).to receive(:chat).and_return(good)
    stub_const("#{described_class}::BATCH", 2)
  end

  def old_reviews(count, **)
    create_list(:google_business_review, count, google_business_profile: profile, reviewed_at: 10.days.ago, **)
  end

  def work_off(times = 10)
    times.times do
      jobs = enqueued_jobs.select { |job| job['job_class'] == described_class.name }
      break if jobs.empty?

      clear_enqueued_jobs
      jobs.each { |job| described_class.perform_now(*ActiveJob::Arguments.deserialize(job['arguments'])) }
    end
  end

  def statuses
    GoogleBusinessReviewSuggestion.group(:status).count
  end

  it 'writes for all of them in batches, each once also when one fails, and publishes nothing' do
    old_reviews(5)
    create(:google_business_review, :replied, google_business_profile: profile)
    allow(client).to receive(:chat).and_return(good, Crm::Ai::Result.failure('timeout', usage: nil), good)
    run = backlog.start!(5)
    work_off

    expect(client).to have_received(:chat).exactly(5).times
    expect(statuses).to eq('waiting' => 4, 'failed' => 1)
    expect(run.reload).to have_attributes(status: 'ok', items_processed: 5, items_created: 4)
    expect(run.details).to include('failed' => 1)
    expect(GoogleBusinessReview.where(replied_by_ai: true)).to be_empty
    expect(backlog.estimate[:count]).to eq(0)
  end

  it 'tells how many of what it wrote still wait for a person' do
    old_reviews(3)
    run = backlog.start!(3)
    work_off
    waiting = -> { GoogleBusiness::SuggestionBacklog.payload(run.reload)[:waiting] }
    expect(waiting.call).to eq(3)

    first, *others = GoogleBusinessReviewSuggestion.order(:id).to_a
    first.google_business_review.update!(reply_text: 'Obrigado!')
    expect(waiting.call).to eq(2)

    others.each { |suggestion| suggestion.update!(status: 'refused') }
    expect(waiting.call).to eq(0)
  end

  it 'does not count what it left without a text as waiting' do
    old_reviews(2)
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.failure('timeout', usage: nil), good)
    run = backlog.start!(2)
    work_off
    expect(GoogleBusinessReviewSuggestion.order(:status).pluck(:status)).to eq(%w[failed waiting])

    GoogleBusinessReviewSuggestion.find_by!(status: 'waiting').update!(status: 'refused')
    expect(GoogleBusiness::SuggestionBacklog.payload(run.reload)[:waiting]).to eq(0)
  end

  it 'never writes for more than the person confirmed' do
    old_reviews(3)
    backlog.start!(2)
    old_reviews(2)
    work_off
    expect(client).to have_received(:chat).twice
  end

  it 'stops at the first refusal of the account, with the reason, and leaves the reviews for later' do
    old_reviews(3)
    { Crm::Ai::Result.failure('unauthorized', usage: nil, refused: true) => 'unauthorized',
      Crm::Ai::Result.blocked(:provider_missing, usage: nil) => 'provider' }.each_with_index do |(refusal, stopped), index|
      allow(client).to receive(:chat).and_return(refusal)
      run = backlog.start!(3)
      work_off

      expect(client).to have_received(:chat).exactly(index + 1).times
      expect(run.reload.status).not_to eq('running')
      expect(GoogleBusiness::SuggestionBacklog.payload(run)).to include(stopped: stopped, processed: 0)
      expect(backlog.estimate[:count]).to eq(3)
    end
  end

  it 'says why it wrote nothing' do
    old_reviews(1)
    reasons = lambda do |run|
      GoogleBusiness::SuggestionBacklog.payload(run.reload).slice(:status, :stopped, :skip_reason).values
    end
    { provider_missing: 'provider', disabled: 'disabled' }.each do |blocked, stopped|
      allow(client).to receive(:chat).and_return(Crm::Ai::Result.blocked(blocked, usage: nil))
      run = backlog.start!(1)
      work_off
      expect(reasons.call(run)).to eq(['skipped', stopped, blocked.to_s])
    end

    run = backlog.start!(1)
    backlog.cancel!
    expect(reasons.call(run)).to eq(%w[skipped cancelled cancelled])

    run = backlog.start!(1)
    GoogleBusinessReview.update_all(reply_text: 'Respondida') # rubocop:disable Rails/SkipsModelValidations
    work_off
    expect(reasons.call(run)).to eq(['skipped', nil, 'nothing_new'])
  end

  it 'keeps what was done when the credit ends in the middle' do
    old_reviews(3)
    allow(client).to receive(:chat).and_return(good, Crm::Ai::Result.failure('payment_required', usage: nil, refused: true))
    run = backlog.start!(3)
    work_off

    expect(client).to have_received(:chat).twice
    expect(run.reload).to have_attributes(status: 'ok', items_processed: 1)
    expect(run.stopped_code).to eq('payment_required')
  end

  it 'ends when the provider fails for all of them' do
    old_reviews(12)
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.failure('timeout', usage: nil))
    run = backlog.start!(12)
    work_off(20)

    expect(run.reload.status).not_to eq('running')
    expect(run.stopped_code).to eq('no_answer')
  end

  it 'waits when the provider asks to slow down and asks for the same review again' do
    old_reviews(1)
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.failure('rate_limited', usage: nil), good)
    run = backlog.start!(1)
    work_off(1)
    expect(enqueued_jobs.last['scheduled_at']).to be_present
    work_off

    expect(run.reload).to have_attributes(status: 'ok', items_processed: 1)
    expect(statuses).to eq('waiting' => 1)
  end

  it 'goes on after an error to save one of them, without asking for it again' do
    reviews = old_reviews(3)
    allow(GoogleBusiness::SuggestedReply).to receive(:new).and_wrap_original do |original, review, **options|
      reply = original.call(review, **options)
      allow(reply).to receive(:keep).and_raise(ActiveRecord::StatementInvalid) if review.id == reviews.second.id
      reply
    end
    run = backlog.start!(3)
    work_off

    expect(client).to have_received(:chat).exactly(3).times
    expect(run.reload).to have_attributes(status: 'ok', items_processed: 3, items_created: 2)
    expect(run.details['failed']).to eq(1)
  end

  it 'goes on where it was after an interruption, and stops when somebody cancels' do
    old_reviews(6)
    run = backlog.start!(6)
    work_off(1)
    clear_enqueued_jobs
    expect(run.reload.items_processed).to eq(2)

    described_class.perform_now(run.id)
    expect(run.reload.items_processed).to eq(4)
    expect(client).to have_received(:chat).exactly(4).times

    backlog.cancel!
    work_off
    expect(client).to have_received(:chat).exactly(4).times
    expect(run.reload.stopped_code).to eq('cancelled')
  end

  it 'stops at the ceiling of the cost' do
    old_reviews(4)
    run = backlog.start!(4)
    allow(client).to receive(:chat) do
      create(:crm_ai_usage, account: account, background_run: run, cost_cents: run.details['cap_cents'].to_f + 1)
      good
    end
    work_off

    expect(client).to have_received(:chat).once
    expect(run.reload.stopped_code).to eq('cost_cap')
  end

  it 'estimates the cost and has one run at a time' do
    expect(backlog.start!(3)).to be_nil
    old_reviews(2)
    expect(backlog.estimate).to include(count: 2, over_budget: false, problem: nil)
    expect(backlog.estimate[:total_cents]).to be_positive
    expect(backlog.estimate[:cap_cents]).to be > backlog.estimate[:total_cents]

    expect(backlog.start!(2)).to be_present
    expect(backlog.start!(2)).to be_nil
  end
end

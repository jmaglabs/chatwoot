require 'rails_helper'

RSpec.describe Social::GooglePostRules do
  let(:account) { create(:account, reporting_timezone: 'Brasilia') }
  let(:connection) { create(:google_business_connection, :connected, account: account) }
  let(:profile) { create(:google_business_profile, google_business_connection: connection) }
  let(:photo) { create(:social_media_file, account: account, width: 800, height: 600) }
  let(:event) { { topic: 'event', title: 'Feira', starts_at: '2027-01-02T09:00', ends_at: '2027-01-02T18:00' } }
  let(:kind) { {} }
  let(:publication) { account.social_publications.new(request_id: SecureRandom.uuid, **kind) }

  before { stub_request(:post, %r{graph.facebook.com/.*/subscribed_apps}).to_return_json(body: { success: true }) }

  around { |example| travel_to(Time.utc(2027, 1, 2, 20)) { example.run } } # 17:00 in Brasília

  def save(to: publication, **params)
    Social::SavePublication.new(to, account.inboxes, google_profiles: GoogleBusinessProfile.where(account_id: account.id))
                           .perform({ send: 'now', caption: 'Promo', google_profile_ids: [profile.id], **params })
  end

  # Always a new one: a refused one keeps what was refused.
  def refusal(**params)
    save(to: account.social_publications.new(request_id: SecureRandom.uuid, **kind), **params)
    nil
  rescue Social::SavePublication::Refused => e
    e.message
  rescue ActiveRecord::RecordInvalid => e
    e.record.errors.full_messages.join(' ')
  end

  def text(reason, **values)
    I18n.t("social.publications.errors.#{reason}", **values)
  end

  it 'takes a text, a photo, a button, an event and an offer', :aggregate_failures do
    offer = { **event, topic: 'offer', coupon: 'FEIRA', redeem_url: 'https://loja.test' }
    button = { action: 'book', action_url: 'https://loja.test' }
    [{}, { file_ids: [photo.id] }, { file_ids: [photo.id], google_post: button }, { google_post: { action: 'call' } },
     { google_post: event }, { google_post: offer, caption: '' }].each { |params| expect(refusal(**params)).to be_nil, params.inspect }
    expect(SocialPublication.publishing.count).to eq(6)
  end

  it 'says what Google does not take', :aggregate_failures do
    video = create(:social_media_file, account: account, kind: 'video')
    small = create(:social_media_file, account: account, width: 200, height: 600)
    long = create(:social_media_file, account: account, width: 300, height: 3_000)
    {
      { caption: '' } => text(:google_text),
      { caption: 'a' * 1_501 } => text(:caption_long, network: 'Google', count: 1_500),
      { file_ids: [video.id] } => text(:google_video),
      { file_ids: [small.id] } => text(:google_photo_small, count: 250),
      { file_ids: [long.id] } => text(:google_photo_long, count: 250),
      { google_post: { action: 'shop' } } => text(:google_button_link),
      { google_post: { action: 'shop', action_url: 'loja.test' } } => text(:google_button_link),
      { google_post: event.except(:title) } => text(:google_title),
      { google_post: { **event, title: 'a' * 59 } } => text(:google_title_long, count: 58),
      { google_post: event.except(:ends_at) } => text(:google_dates),
      { google_post: { **event, starts_at: '2027-02-31T09:00' } } => text(:google_dates),
      { google_post: { **event, ends_at: '2027-01-02T09:00' } } => text(:google_dates_order),
      { google_post: { **event, ends_at: '2027-01-02T17:00' } } => text(:google_dates_past),
      { google_post: { **event, topic: 'offer', redeem_url: 'javascript:alert(1)' } } => text(:google_redeem_link)
    }.each { |params, message| expect(refusal(**params)).to eq(message), params.inspect }
    expect(SocialPublication.count).to eq(0)
  end

  it 'takes a long photo that is still wide enough, or that is cut' do
    files = [[300, 2_400], [300, 3_000]].map { |width, height| create(:social_media_file, account: account, width: width, height: height) }
    expect(refusal(file_ids: [files.first.id])).to be_nil
    expect(refusal(file_ids: [files.last.id], image_format: 'square')).to be_nil
  end

  it 'looks at the end of the event in the hour it goes out' do
    expect(refusal(google_post: event, send: 'schedule', scheduled_at: '2027-01-02T18:00')).to eq(text(:google_dates_past))
    expect(refusal(google_post: event, send: 'schedule', scheduled_at: '2027-01-02T17:30')).to be_nil
  end

  it 'does not send an event to the networks that have none' do
    page = create(:channel_facebook_page, account: account, page_id: 'page-1', inbox: create(:inbox, account: account))
    expect(refusal(google_post: event, inbox_ids: [page.inbox.id])).to eq(text(:google_only))
    expect(refusal(inbox_ids: [page.inbox.id])).to be_nil
  end

  it 'asks to connect again before sending to a profile without login' do
    profile.update!(lost_at: Time.current)
    expect(refusal).to eq(text(:google_disconnected, titles: profile.title))
    expect(refusal(send: 'draft')).to be_nil
  end

  it 'keeps only what it knows, and only profiles of the account' do
    save(send: 'draft', google_post: { topic: 'party', action: 'hack', title: "Fei\0ra ", coupon: ' ', other: 'x' })
    expect(publication.reload.google_post).to eq('title' => 'Feira')
    expect(refusal(google_profile_ids: [create(:google_business_profile).id])).to eq(text(:inbox_gone))
  end

  it 'keeps no date that does not exist, not even in a draft' do
    save(send: 'draft', google_post: { **event, starts_at: 'abacaxi', ends_at: '2027-02-31T09:00' })
    expect(publication.reload.google_post).to eq('topic' => 'event', 'title' => 'Feira')
    save(send: 'draft', google_post: { **event, starts_at: '2027-1-2T9:0' })
    expect(publication.reload.google_post).to eq(event.except(:starts_at).stringify_keys)
  end

  context 'with a story' do
    let(:kind) { { kind: 'story', image_format: 'whole' } }

    it 'takes none' do
      expect(refusal(file_ids: [photo.id])).to eq(text(:story_to_google))
    end
  end
end

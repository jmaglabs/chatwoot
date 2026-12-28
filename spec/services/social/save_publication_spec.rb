require 'rails_helper'

RSpec.describe Social::SavePublication do
  let(:account) { create(:account, reporting_timezone: 'Brasilia') }
  let(:instagram) { create(:channel_instagram, account: account, auth_type: 'unified_login', instagram_id: 'ig-1', expires_at: nil).inbox }
  let(:facebook) { create(:channel_facebook_page, account: account, page_id: 'page-1', inbox: create(:inbox, account: account)).inbox }
  let(:photo) { create(:social_media_file, account: account) }
  let(:video) { create(:social_media_file, account: account, kind: 'video', duration_ms: 20_000) }
  let(:request_id) { SecureRandom.uuid }

  before { stub_request(:post, %r{graph.facebook.com/.*/subscribed_apps}).to_return_json(body: { success: true }) }

  def publication
    account.social_publications.find_or_initialize_by(request_id: request_id)
  end

  def save(**params)
    described_class.new(publication, account.inboxes).perform(params)
  end

  # What it says when it does not take the post; nil when it does.
  def refusal(**params)
    save(send: 'now', **params)
    nil
  rescue described_class::Refused => e
    e.message
  rescue ActiveRecord::RecordInvalid => e
    e.record.errors.full_messages.join(' ')
  end

  def text(reason, **values)
    I18n.t("social.publications.errors.#{reason}", **values)
  end

  it 'keeps a draft as it is, even incomplete, with the files in the order chosen' do
    save(caption: 'Promo', image_format: 'square', file_ids: [video.id, photo.id], inbox_ids: [])

    expect(publication).to have_attributes(status: 'draft', caption: 'Promo', image_format: 'square', files: [video, photo], targets: [])
    save(caption: '', file_ids: [photo.id], inbox_ids: [instagram.id])
    expect(publication).to have_attributes(caption: '', image_format: 'square', files: [photo])
    expect(publication.targets.map(&:inbox)).to eq([instagram])
    save(caption: "Pro\0mo")
    expect(publication.caption).to eq('Promo')
  end

  it 'schedules for the time typed, in the timezone of the account' do
    travel_to(Time.utc(2026, 12, 28, 12)) do
      save(send: 'schedule', scheduled_at: '2026-12-30T14:30', caption: 'Promo', inbox_ids: [facebook.id])

      expect(publication).to have_attributes(status: 'scheduled', scheduled_at: Time.utc(2026, 12, 30, 17, 30))
      { '' => :time_missing, 'amanhã' => :time_missing, '2027-02-31T10:00' => :time_missing,
        '2026-12-28T08:59' => :time_past, '2027-12-29T10:00' => :time_far }.each do |time, reason|
        expect(refusal(send: 'schedule', scheduled_at: time, caption: 'Promo', inbox_ids: [facebook.id])).to eq(text(reason))
      end
      expect(publication).to be_scheduled
    end
  end

  it 'sends now, one job for each network' do
    save(send: 'now', caption: 'Promo', file_ids: [photo.id], inbox_ids: [instagram.id, facebook.id])

    expect(publication).to be_publishing
    expect(publication.targets.map(&:status)).to eq(%w[publishing publishing])
    publication.targets.each { |target| expect(Social::PublishTargetJob).to have_been_enqueued.with(target) }
  end

  it 'takes only the files and the networks of the account' do
    stranger = create(:social_media_file)
    expect(refusal(file_ids: [photo.id, stranger.id], inbox_ids: [instagram.id])).to eq(text(:file_gone))
    expect(SocialPublication.count).to eq(0)

    other = create(:channel_instagram, auth_type: 'unified_login', instagram_id: 'ig-2').inbox
    expect(refusal(file_ids: [photo.id], inbox_ids: [instagram.id, other.id])).to eq(text(:inbox_gone))
    expect(SocialPublication.count).to eq(0)
  end

  it 'does not touch what went out or may have' do
    %w[publishing published].each do |status|
      publication.update!(status: status)
      expect(refusal(caption: 'Outra', inbox_ids: [facebook.id])).to eq(text(:already_sent))
    end

    failed = create(:social_publication, account: account, status: 'failed', inboxes: [instagram, facebook])
    failed.targets.first.failed!
    failed.targets.last.unconfirmed!
    expect(failed).not_to be_editable
    failed.targets.last.failed!
    expect(failed).to be_editable
  end

  describe 'what the networks take' do
    let(:both) { [instagram.id, facebook.id] }

    it 'asks Instagram for a file, without a link, and a video of a length it accepts' do
      short = create(:social_media_file, account: account, kind: 'video', duration_ms: 2_000)
      unknown = create(:social_media_file, account: account, kind: 'video', duration_ms: nil)

      expect(refusal(caption: 'Oi', inbox_ids: both)).to eq(text(:instagram_file))
      expect(refusal(link: 'https://uucab.com.br', inbox_ids: both)).to eq("#{text(:instagram_file)} #{text(:instagram_link)}")
      expect(refusal(file_ids: [short.id], inbox_ids: both)).to eq(text(:instagram_video))
      expect(refusal(file_ids: [unknown.id], inbox_ids: both)).to be_nil
    end

    it 'counts the characters, the hashtags and the mentions of Instagram' do
      {
        'a' * 2_201 => text(:caption_long, network: 'Instagram', count: 2_200),
        '#promo ' * 31 => text(:hashtags, count: 30),
        '@loja ' * 21 => text(:mentions, count: 20)
      }.each do |caption, reason|
        expect(refusal(caption: caption, file_ids: [photo.id], inbox_ids: [instagram.id])).to eq(reason)
      end
      expect(refusal(caption: "#{'#promo ' * 30}#{'a@b.com ' * 21}", file_ids: [photo.id], inbox_ids: [instagram.id])).to be_nil
    end

    it 'asks Facebook for something to show, and takes one video alone' do
      expect(refusal(caption: ' ', inbox_ids: [facebook.id])).to eq(text(:empty))
      expect(refusal(file_ids: [photo.id, video.id], inbox_ids: both)).to eq(text(:facebook_video))
      expect(refusal(file_ids: [photo.id, video.id], inbox_ids: [instagram.id])).to be_nil
    end

    it 'takes a complete link, in a post without files' do
      ['uucab.com.br', 'ftp://uucab.com.br', 'https://', 'https://a b'].each do |link|
        expect(refusal(link: link, inbox_ids: [facebook.id])).to eq(text(:link_invalid))
      end
      expect(refusal(link: 'https://uucab.com.br', file_ids: [photo.id], inbox_ids: [facebook.id])).to eq(text(:link_with_files))
      expect(refusal(link: 'https://uucab.com.br', inbox_ids: [facebook.id])).to be_nil
    end

    it 'takes up to ten files' do
      ids = create_list(:social_media_file, 11, account: account).map(&:id)
      expect(refusal(file_ids: ids, inbox_ids: [instagram.id])).to eq(text(:too_many_files, count: 10))
    end
  end
end

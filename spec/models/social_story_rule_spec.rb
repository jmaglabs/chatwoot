require 'rails_helper'

RSpec.describe SocialStoryRule do
  let(:account) { create(:account, reporting_timezone: 'Brasilia') }
  let(:page) do
    stub_request(:post, %r{graph.facebook.com/.*/subscribed_apps}).to_return_json(body: { success: true })
    create(:channel_facebook_page, account: account, page_id: 'page-1', inbox: create(:inbox, account: account)).inbox
  end
  let(:video) { create(:social_media_file, account: account, kind: 'video', duration_ms: 10_000, width: 1080, height: 1920) }
  let(:rule) { build(:social_story_rule, account: account, file: video, inboxes: [page]) }

  def problems(**changes)
    rule.assign_attributes(changes)
    rule.valid?
    rule.errors.map(&:message)
  end

  def text(key, **values)
    I18n.t("social.stories.errors.#{key}", **values)
  end

  it 'keeps the days, the times and the people in order, without repeating' do
    rule.update!(weekdays: [5, 1, 5], times: ['18:00', '', '09:00', '18:00'], mentions: ['@loja', 'LOJA', 'not a name', ' maria.s '])
    expect(rule).to have_attributes(weekdays: [1, 5], times: %w[09:00 18:00], mentions: %w[loja maria.s])
  end

  it 'asks for a name, days, times, a network and what to post' do
    expect(problems).to be_empty
    expect(problems(name: ' ', weekdays: [], times: ['25:00'])).to eq([text(:name_blank), text(:no_days), text(:no_times)])
    expect(problems(name: 'Dia', weekdays: [7], times: ['9:00'])).to eq([text(:no_days), text(:no_times)])
    expect(problems(weekdays: [1], times: ['09:00'], inboxes: [])).to eq([text(:no_network)])
    expect(problems(inboxes: [page], file: nil)).to eq([text(:no_source)])
    expect(problems(file: video, collection: create(:social_media_collection, account: account))).to eq([text(:no_source)])
  end

  it 'asks for a file that the networks take as a story' do
    expect(problems(file: build(:social_media_file, kind: 'video', duration_ms: 90_000, width: 1920, height: 1080)))
      .to eq([text(:video_length), text(:facebook_video_small)])
    expect(problems(file: nil, collection: create(:social_media_collection, account: account))).to eq([text(:collection_unfit)])
  end

  it 'can be turned off without its file' do
    rule.save!
    rule.file = nil
    expect(rule.update(active: false)).to be(true)
  end

  it 'tells its next time, in the timezone of the account' do
    travel_to(Time.utc(2027, 1, 4, 12, 0, 1)) # a Monday, just after 09:00 there
    expect(problems(weekdays: [1], times: ['09:00'])).to be_empty
    expect(rule.next_time).to eq(Time.utc(2027, 1, 11, 12))
    rule.active = false
    expect(rule.next_time).to be_nil
  end

  it 'holds its file and its collection in the library while it is on' do
    collection = create(:social_media_collection, account: account)
    collection.files << video
    rule.save!
    other = create(:social_story_rule, account: account, collection: collection, inboxes: [page])

    expect(video.destroy).to be(false)
    expect(video.errors[:base]).to eq([I18n.t('social.library.errors.file_in_rule', count: 1)])
    expect(collection.destroy).to be(false)
    expect(collection.errors[:base]).to eq([I18n.t('social.library.errors.collection_in_rule', count: 1)])

    other.update!(active: false)
    expect(collection.destroy).to be_truthy
    expect(other.reload.collection).to be_nil
  end

  it 'leaves with the account' do
    rule.save!
    expect { account.destroy! }.to change(described_class, :count).by(-1)
  end
end

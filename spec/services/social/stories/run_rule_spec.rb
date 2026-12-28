require 'rails_helper'

# What must never happen here is the same time going out twice.
RSpec.describe Social::Stories::RunRule do
  let(:account) { create(:account, reporting_timezone: 'Brasilia') }
  let(:inbox) { create(:channel_instagram, account: account, auth_type: 'unified_login', instagram_id: 'ig-1', expires_at: nil).inbox }
  let(:collection) { create(:social_media_collection, account: account) }
  let!(:photos) { create_list(:social_media_file, 3, account: account, collections: [collection]) }
  # A Monday, 08:30 there.
  let(:morning) { Time.utc(2027, 1, 4, 11, 30) }
  let(:attributes) { { account: account, collection: collection, inboxes: [inbox], times: %w[09:00 18:00], mentions: ['@Loja'], weekdays: [1, 2] } }
  let(:rule) { create(:social_story_rule, **attributes) }

  before do
    travel_to(morning)
    rule
  end

  def run_at(time)
    travel_to(time)
    described_class.new(SocialStoryRule.find(rule.id)).perform
  end

  it 'sends one story at each time of the account, however many times it runs' do
    expect { run_at(morning + 29.minutes) }.not_to change(SocialPublication, :count)
    expect { 3.times { run_at(morning + 30.minutes) } }.to have_enqueued_job(Social::PublishTargetJob).once

    story = rule.publications.sole
    expect(story).to have_attributes(kind: 'story', status: 'publishing', image_format: 'whole', mentions: ['Loja'], caption: nil, account: account)
    expect(story.targets.sole.inbox).to eq(inbox)
    expect(rule.slots.sole).to have_attributes(publication: story, runs_at: morning + 30.minutes, error_kind: nil)
  end

  it 'takes the time only once, even when the mark of what was looked at is lost' do
    run_at(morning + 30.minutes)
    rule.update_columns(checked_at: morning) # rubocop:disable Rails/SkipsModelValidations

    expect { run_at(morning + 31.minutes) }.not_to change(SocialPublication, :count)
  end

  it 'only goes on the chosen days' do
    expect { run_at(morning + 2.days + 30.minutes) }.not_to change(SocialPublication, :count)
  end

  it 'goes through the whole collection before repeating, and then starts by the oldest' do
    sent = (0..4).map do |index|
      run_at(morning + (index / 2).weeks + 30.minutes + (index.odd? ? 9.hours : 0.seconds))
      rule.publications.order(:id).last.files.sole
    end

    expect(sent.first(3)).to match_array(photos)
    expect(sent.last(2)).to eq(sent.first(2))
  end

  it 'leaves out what the network does not take as a story' do
    SocialMediaFile.where(id: photos.first(2)).update_all(kind: 'video', duration_ms: 61_000) # rubocop:disable Rails/SkipsModelValidations
    run_at(morning + 30.minutes)
    expect(rule.publications.sole.files.sole).to eq(photos.last)
  end

  it 'does nothing while it is off, nor sends what passed meanwhile when it is turned on' do
    rule.update!(active: false)
    run_at(morning + 31.minutes)
    rule.update!(active: true)
    run_at(morning + 32.minutes)

    expect(rule.slots).to be_empty
  end

  it 'does not send what is more than an hour late, and says so' do
    expect { run_at(morning + 3.hours) }.to have_enqueued_mail(AdministratorNotifications::SocialMailer, :story_rule_failed).once
    expect(rule.slots.sole).to have_attributes(error_kind: 'late', publication: nil)
  end

  it 'tells the administrators once that the collection is empty' do
    collection.items.delete_all

    expect { run_at(morning + 30.minutes) }.to have_enqueued_mail(AdministratorNotifications::SocialMailer, :story_rule_failed).once
    expect { run_at(morning + 570.minutes) }.not_to have_enqueued_mail(AdministratorNotifications::SocialMailer, :story_rule_failed)
    expect(rule.slots.pluck(:error_kind)).to eq(%w[collection_empty collection_empty])
  end

  it 'keeps why a story could not be made, and nothing else of it' do
    rule.rule_inboxes.delete_all
    run_at(morning + 30.minutes)

    expect(rule.slots.sole).to have_attributes(error_kind: 'refused', error_detail: I18n.t('social.publications.errors.no_network'))
    expect(SocialPublication.count).to eq(0)
  end

  it 'keeps why in the language of the account' do
    account.update!(locale: 'pt_BR')
    rule.rule_inboxes.delete_all
    run_at(morning + 30.minutes)

    expect(rule.slots.sole.error_detail).to eq(I18n.t('social.publications.errors.no_network', locale: 'pt_BR'))
  end

  context 'with one file' do
    let(:attributes) { { account: account, file: photos.first, inboxes: [inbox], times: ['09:00'] } }

    it 'sends it each time' do
      run_at(morning + 30.minutes)
      run_at(morning + 1.day + 30.minutes)
      expect(rule.publications.map { |story| story.files.sole }).to eq([photos.first, photos.first])
    end
  end
end

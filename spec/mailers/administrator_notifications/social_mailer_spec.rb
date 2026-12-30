require 'rails_helper'
require Rails.root.join 'spec/mailers/administrator_notifications/shared/smtp_config_shared.rb'

RSpec.describe AdministratorNotifications::SocialMailer do
  include_context 'with smtp config'

  let!(:account) { create(:account) }
  let!(:administrator) { create(:user, :administrator, email: 'admin@example.com', account: account) }
  let(:inbox) { create(:channel_instagram, account: account, auth_type: 'unified_login', instagram_id: 'ig-1', expires_at: nil).inbox }
  let(:publication) { create(:social_publication, account: account, caption: 'Promo <b>', status: 'failed', inboxes: [inbox]) }

  it 'tells the administrators where it failed, why and what to do' do
    publication.targets.sole.update!(status: 'failed', error_kind: 'daily_limit', error_detail: 'internal detail')

    mail = described_class.with(account: account).publication_failed(publication).deliver_now

    expect(mail.to).to contain_exactly(administrator.email)
    expect(mail.subject).to eq(I18n.t('social.publications.email.subject'))
    expect(mail.body.encoded).to include('Promo &lt;b&gt;', I18n.t('social.publications.failures.daily_limit.title'), 'social/posts?view=failed')
    expect(mail.body.encoded).not_to include('internal detail')
  end

  it 'takes to the stories when it was one, and tells about an automatic one that was not sent' do
    publication.update!(kind: 'story', image_format: 'whole')
    mail = described_class.with(account: account).publication_failed(publication).deliver_now
    expect(mail.subject).to eq(I18n.t('social.stories.email.subject'))
    expect(mail.body.encoded).to include('social/stories?view=failed')

    rule = create(:social_story_rule, account: account, name: 'Dia <i>', file: create(:social_media_file, account: account), inboxes: [inbox])
    slot = rule.slots.create!(runs_at: 1.minute.ago, error_kind: 'no_file')
    mail = described_class.with(account: account).story_rule_failed(slot).deliver_now
    expect(mail.body.encoded).to include('Dia &lt;i&gt;', I18n.t('social.stories.slot_errors.no_file'), 'social/stories?view=automatic')
  end

  it 'speaks of Google in what goes to Google, and takes to its page only when nothing else failed there' do
    profile = create(:google_business_profile, google_business_connection: create(:google_business_connection, :connected, account: account))
    google = publication.targets.create!(google_business_profile: profile, status: 'failed', error_kind: 'temporary')
    mail = described_class.with(account: account).publication_failed(publication.reload).deliver_now
    expect(mail.body.encoded).to include('Google (Loja de Teste)', I18n.t('social.publications.google_failures.temporary.title'),
                                         '/social/posts?view=failed')

    publication.targets.where.not(id: google.id).delete_all
    google.update!(error_kind: 'late')
    mail = described_class.with(account: account).publication_failed(publication.reload).deliver_now
    expect(mail.body.encoded).to include(I18n.t('social.publications.failures.late.title'), '/google-business/posts?view=failed')
  end

  it 'says when the network is gone' do
    publication.targets.delete_all
    mail = described_class.with(account: account).publication_failed(publication.reload).deliver_now
    expect(mail.body.encoded).to include(I18n.t('social.publications.failures.no_network.title'))
  end
end

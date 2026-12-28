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

  it 'says when the network is gone' do
    publication.targets.delete_all
    mail = described_class.with(account: account).publication_failed(publication.reload).deliver_now
    expect(mail.body.encoded).to include(I18n.t('social.publications.failures.no_network.title'))
  end
end

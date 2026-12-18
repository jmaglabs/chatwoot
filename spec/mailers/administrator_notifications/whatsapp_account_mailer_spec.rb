require 'rails_helper'
require Rails.root.join 'spec/mailers/administrator_notifications/shared/smtp_config_shared.rb'

RSpec.describe AdministratorNotifications::WhatsappAccountMailer do
  include_context 'with smtp config'

  let(:account) { create(:account, locale: 'pt_BR') }
  let!(:administrator) { create(:user, :administrator, email: 'admin@example.com', account: account) }
  let(:inbox) { create(:inbox, account: account, name: 'Loja Teste') }

  before { create(:user, role: :agent, email: 'agent@example.com', account: account) }

  it 'goes only to the administrators, in the account language, with the inbox link', :aggregate_failures do
    data = { 'name' => 'promo_<b>teste</b>', 'language' => 'pt_BR', 'reason' => 'SCAM' }
    mail = described_class.with(account: account).notice('template_rejected', data, inbox).deliver_now
    body = mail.html_part&.decoded || mail.decoded

    expect(mail.to).to contain_exactly(administrator.email)
    expect(mail.subject).to start_with('A Meta reprovou o modelo')
    expect(body).to include('Loja Teste', 'parece golpe', "/app/accounts/#{account.id}/settings/inboxes/#{inbox.id}")
    expect(body).not_to include('<b>teste</b>')
  end
end

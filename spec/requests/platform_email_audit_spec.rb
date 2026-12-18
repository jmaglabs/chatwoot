require 'rails_helper'

RSpec.describe 'Platform email audit', type: :request do
  include_context 'with installation SMTP encryption'

  let(:audit_path) { '/super_admin/email_audits' }

  # Specs without a transaction may leave records of the emails they send.
  before { PlatformEmailDelivery.delete_all }

  def audit(recipients, kind: 'password_reset', state: :sent, **attributes)
    PlatformEmailDelivery.create!(delivery_key: SecureRandom.uuid, smtp_source: 'stack',
                                  kind: kind, state: state, recipients: recipients, **attributes)
  end

  def open_page(path = audit_path, **params)
    with_modified_env(DEFAULT_LOCALE: 'pt_BR') { get path, params: params }
  end

  def send_test(server)
    post send_test_super_admin_smtp_settings_path,
         params: { recipient: 'dest@example.com', smtp: smtp_form(address: '127.0.0.1', port: server.port, security: 'none') }
  end

  context 'when it is not a super admin' do
    it 'is closed to visitors and to account administrators' do
      record = audit('ana@example.com')
      [nil, create(:user, account: create(:account), role: :administrator)].each do |user|
        sign_in(user) if user
        [audit_path, "#{audit_path}/#{record.id}"].each do |path|
          get path
          expect(response).to have_http_status(:redirect)
          expect(response.body).not_to include('ana@example.com')
        end
      end
    end
  end

  context 'when it is a super admin' do
    before { sign_in(create(:super_admin), scope: :super_admin) }

    it 'lists the emails below the webhook audit in the menu' do
      account = create(:account, name: 'Loja Exemplo')
      audit('ana@example.com', kind: 'user_invitation', account_id: account.id)
      audit('bia@example.com', state: :failed, reason: 'login_refused', server_code: '535 5.7.8', account_id: 0)
      open_page

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('ana@example.com', 'Convite de usuário', 'Loja Exemplo', 'Enviado', 'Falhou', 'O servidor recusou o login',
                                       'Conta 0 (excluída)', 'Não garante que ela chegou na caixa de entrada')
      menu = Nokogiri::HTML(response.body).css('a').map { |link| link['href'] }
      expect(menu[menu.index('/super_admin/webhook_audits') + 1]).to eq(audit_path)
    end

    it 'shows the details of one email, with no way to send it again' do
      record = audit('ana@example.com', state: :failed, reason: 'try_later', server_code: '421 4.7.0', attempts: 3,
                                        sender: 'Painel <painel@example.com>', message_id: 'abc@example.com')
      open_page("#{audit_path}/#{record.id}")

      expect(response.body).to include('Redefinição de senha', 'O servidor recusou por enquanto', '421 4.7.0', 'Painel &lt;painel@example.com&gt;',
                                       'abc@example.com', 'O da stack', 'Última tentativa')
      expect(Nokogiri::HTML(response.body).css("form[action^='#{audit_path}']")).to be_empty
    end

    it 'filters by type, status, period and recipient' do
      audit('ana@example.com')
      audit('old@example.com', created_at: 10.days.ago)
      audit('failed@example.com', state: :failed)
      audit('invited_100%@example.com', kind: 'user_invitation')

      { { kind: 'user_invitation' } => 'invited_100%', { state: 'failed' } => 'failed',
        { recipient: ' ANA@ ' } => 'ana', { recipient: '_100%' } => 'invited_100%',
        { period: '15', recipient: 'old' } => 'old' }.each do |params, name|
        open_page(**params)
        expect(response.body.scan(/<td[^>]*>([^<@]+)@example\.com/).flatten).to eq([name]), params.inspect
      end
      open_page(period: '7')
      expect(response.body).not_to include('old@example.com')
      open_page(kind: 'other', state: 'other', period: '999')
      expect(response.body).to include('ana@example.com', 'old@example.com')
    end

    it 'keeps the filters on the next page' do
      51.times { |index| audit("user#{index}@example.com") }
      open_page(recipient: 'user')

      expect(response.body).not_to include('user0@example.com')
      expect(CGI.unescapeHTML(response.body)).to match(%r{/super_admin/email_audits\?(page=2&recipient=user|recipient=user&page=2)})
      open_page(recipient: 'user', page: 2)
      expect(response.body).to include('user0@example.com')
    end

    it 'explains an empty list' do
      open_page
      expect(response.body).to include('Nenhum e-mail registrado.', 'os e-mails enviados antes não aparecem')
      open_page(state: 'failed')
      expect(response.body).to include('Nenhum e-mail com esses filtros.', 'Limpar filtros')
    end

    it 'keeps 30 days' do
      kept = audit('kept@example.com', created_at: 29.days.ago)
      old = audit('gone@example.com', created_at: 31.days.ago)
      open_page
      expect(response.body).to include('kept@example.com')
      expect(response.body).not_to include('gone@example.com')
      get "#{audit_path}/#{old.id}"
      expect(response).to have_http_status(:not_found)

      Internal::PrunePlatformEmailDeliveriesJob.perform_now
      expect(PlatformEmailDelivery.ids).to eq([kept.id])
    end

    it 'records the SMTP test, with what failed and without the credentials' do
      FakeSmtpServer.run do |server|
        send_test(server)
        email = PlatformEmailDelivery.last
        expect(email).to have_attributes(kind: 'smtp_test', state: 'sent', smtp_source: 'super_admin', recipients: 'dest@example.com',
                                         sender: 'Painel <painel@admin.test>', message_id: server.emails.first.message_id)
      end
      FakeSmtpServer.run(replies: { 'AUTH' => '535 5.7.8 admin-user admin-secret-1' }) do |server|
        send_test(server)
      end

      expect(PlatformEmailDelivery.last).to have_attributes(state: 'failed', reason: 'login_refused', server_code: '535 5.7.8')
      expect(PlatformEmailDelivery.last.attributes.to_json).not_to match(/admin-user|admin-secret/)
    end

    it 'keeps the searched recipient out of the log' do
      filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)

      expect(filter.filter('recipient' => 'ana@example.com', 'kind' => 'smtp_test')).to eq('recipient' => '[FILTERED]', 'kind' => 'smtp_test')
    end
  end
end

require 'rails_helper'

RSpec.describe 'Super Admin SMTP settings', type: :request do
  include_context 'with installation SMTP encryption'

  let(:super_admin) { create(:super_admin, email: 'root@example.com') }
  let(:path) { super_admin_smtp_settings_path }
  let(:test_path) { send_test_super_admin_smtp_settings_path }
  let(:page) { Nokogiri::HTML(response.body) }

  context 'when it is not a super admin' do
    it 'refuses everything' do
      sign_in(create(:user, account: create(:account), role: :administrator))

      [[:get, path], [:patch, path], [:delete, path], [:post, test_path]].each do |verb, url|
        public_send(verb, url, params: { smtp: smtp_form })
        expect(response).to redirect_to(new_super_admin_session_path)
      end
      expect(InstallationSmtpSettings.current).to be_nil
    end
  end

  context 'when it is a super admin' do
    before { sign_in(super_admin, scope: :super_admin) }

    describe 'GET' do
      it 'shows an empty form with nothing chosen and the stack in use' do
        with_modified_env(SMTP_ADDRESS: 'mail.env.test', SMTP_PASSWORD: 'env-secret', SMTP_USERNAME: 'env-user') { get path }

        expect(page.at('[data-smtp-source]')['data-smtp-source']).to eq('stack')
        expect(page.css('select option[selected]')).to be_empty
        expect(page.at('#smtp_test_recipient')['value']).to eq('root@example.com')
        expect(page.at('button[value="stack"]')).to be_present
        expect(page.at('[data-smtp-advanced]')['open']).to be_nil
      end

      it 'shows the server of the stack, but not its login' do
        with_modified_env(SMTP_ADDRESS: 'mail.env.test', SMTP_PASSWORD: 'env-secret', SMTP_USERNAME: 'env-user') { get path }

        expect(response.body).to include('mail.env.test:587')
        expect(response.body).not_to match(/env-secret|env-user/)
      end

      it 'says when no server is set' do
        with_modified_env(SMTP_ADDRESS: nil) { get path }

        expect(page.at('[data-smtp-source]')['data-smtp-source']).to eq('none')
        expect(page.at('button[value="stack"]')).to be_nil
      end

      it 'shows the saved settings without the password' do
        save_installation_smtp
        get path

        expect(page.at('[data-smtp-source]')['data-smtp-source']).to eq('super_admin')
        expect(page.at('#smtp_address')['value']).to eq('mail.admin.test')
        expect(page.at('#smtp_password')['value']).to be_nil
        expect(response.body).not_to include('admin-secret-1')
        expect(response.body).not_to include(InstallationConfig.find_by(name: 'SMTP_SETTINGS').value['encrypted_password'])
      end

      it 'warns when the saved password cannot be read' do
        save_installation_smtp
        config = InstallationConfig.find_by(name: 'SMTP_SETTINGS')
        config.update!(value: config.value.merge('encrypted_password' => 'not-a-valid-message'))
        get path

        expect(response.body).to include(I18n.t('super_admin.smtp.status.password_unreadable'))
      end

      it 'is linked from the settings' do
        get super_admin_settings_path

        expect(page.css("a[href='#{path}']")).to be_present
      end
    end

    describe 'PATCH' do
      it 'saves the settings' do
        patch path, params: { smtp: smtp_form }

        expect(response).to redirect_to(path)
        expect(InstallationSmtpSettings.current).to have_attributes(address: 'mail.admin.test', password: 'admin-secret-1')
      end

      it 'keeps what was typed, except the password, when something is wrong' do
        patch path, params: { smtp: smtp_form(port: '0', domain: '<script>x</script>') }

        expect(response).to have_http_status(:unprocessable_content)
        expect(page.at('#smtp_username')['value']).to eq('admin-user')
        expect(page.at('#smtp_password')['value']).to be_nil
        expect(page.at('[data-smtp-advanced]')['open']).to be_present
        expect(response.body).to include(I18n.t('super_admin.smtp.hints.retype_password'))
        expect(response.body).not_to match(%r{admin-secret-1|<script>x</script>})
        expect(InstallationSmtpSettings.current).to be_nil
      end

      it 'filters the password out of the logs' do
        filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
        expect(filter.filter(smtp: smtp_form).to_s).not_to include('admin-secret-1')
      end
    end

    describe 'DELETE' do
      it 'goes back to the stack' do
        save_installation_smtp
        with_modified_env(SMTP_ADDRESS: 'mail.env.test') { delete path }

        expect(flash[:notice]).to eq(I18n.t('super_admin.smtp.destroy.removed_stack'))
        expect(InstallationConfig.find_by(name: 'SMTP_SETTINGS')).to be_nil
      end
    end

    describe 'POST send_test' do
      it 'tests what is on the screen without saving it' do
        FakeSmtpServer.run do |server|
          post test_path, params: { recipient: 'dest@example.com', source: 'screen',
                                    smtp: smtp_form(address: '127.0.0.1', port: server.port, security: 'none') }

          expect(response.parsed_body).to include('ok' => true)
          expect(server.emails.first.to).to eq(['dest@example.com'])
        end
        expect(InstallationSmtpSettings.current).to be_nil
      end

      it 'uses the saved password only for the saved server' do
        FakeSmtpServer.run do |server|
          form = smtp_form(address: '127.0.0.1', port: server.port, security: 'none')
          save_installation_smtp(form)
          post test_path, params: { recipient: 'dest@example.com', smtp: form.merge(password: '') }
          expect(response.parsed_body['ok']).to be(true)

          post test_path, params: { recipient: 'dest@example.com', smtp: form.merge(password: '', address: 'localhost') }
          expect(response.parsed_body).to include('ok' => false, 'message' => I18n.t('super_admin.smtp.errors.password_other_server'))
          expect(server.emails.size).to eq(1)
        end
      end

      it 'says what went wrong' do
        FakeSmtpServer.run(replies: { 'AUTH' => '535 wrong' }) do |server|
          post test_path, params: { recipient: 'dest@example.com',
                                    smtp: smtp_form(address: '127.0.0.1', port: server.port, security: 'none') }
        end

        expect(response.parsed_body).to eq('ok' => false, 'message' => I18n.t('super_admin.smtp.test.errors.login_refused'),
                                           'detail' => I18n.t('super_admin.smtp.test.server_reply', reply: '535 wrong'))
      end

      it 'tests the stack' do
        FakeSmtpServer.run do |server|
          allow(ActionMailer::Base).to receive(:smtp_settings).and_return(address: '127.0.0.1', port: server.port)
          with_modified_env(SMTP_ADDRESS: '127.0.0.1') { post test_path, params: { recipient: 'dest@example.com', source: 'stack' } }

          expect(response.parsed_body['ok']).to be(true)
          expect(server.emails.size).to eq(1)
        end
      end

      it 'refuses a bad recipient and a stack without SMTP' do
        post test_path, params: { recipient: "a@example.com\nBcc: b@example.com", smtp: smtp_form }
        expect(response.parsed_body['message']).to eq(I18n.t('super_admin.smtp.errors.recipient_invalid'))

        with_modified_env(SMTP_ADDRESS: nil) { post test_path, params: { recipient: 'a@example.com', source: 'stack' } }
        expect(response.parsed_body['message']).to eq(I18n.t('super_admin.smtp.errors.stack_missing'))
      end
    end
  end

  it 'has a text in both languages for every error of the test' do
    reasons = %i[login_refused server_not_found address_not_allowed connection_refused connection_dropped timeout wrong_security
                 starttls_unsupported certificate message_refused invalid_settings unexpected]
    %i[en pt_BR].product(reasons).each do |locale, reason|
      expect(I18n.exists?("super_admin.smtp.test.errors.#{reason}", locale, fallback: false)).to be(true)
    end
  end
end

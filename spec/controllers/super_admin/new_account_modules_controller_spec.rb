require 'rails_helper'

RSpec.describe 'Super Admin resources of new accounts', type: :request do
  let(:super_admin) { create(:super_admin) }
  let(:path) { super_admin_new_account_modules_path }

  def page
    Nokogiri::HTML(response.body)
  end

  def saved_config
    InstallationConfig.find_by(name: AccountModules::NEW_ACCOUNT_CONFIG)
  end

  it 'is refused to a visitor who is not signed in' do
    get path
    expect(response).to have_http_status(:redirect)

    patch path, params: { modules: [''] }
    expect(response).to have_http_status(:redirect)
    expect(saved_config).to be_nil
  end

  context 'when signed in' do
    before { sign_in(super_admin, scope: :super_admin) }

    it 'shows every module, on as today until a choice is saved' do
      get path

      expect(response).to have_http_status(:success)
      boxes = page.css('[data-new-account-modules] input[type=checkbox][name="modules[]"]')
      expect(boxes.map { |box| box['value'] }).to eq(AccountModules::GROUPS.values.flatten)
      expect(boxes.reject { |box| box['checked'] }.map { |box| box['value'] }).to eq(%w[meta_capi])
    end

    it 'saves the choice for new accounts without changing the existing ones' do
      account = create(:account)
      kept = AccountModules::DEFAULT_ON - %w[ai_agents whatsapp_outbound_calls]

      patch path, params: { modules: ['', *kept, 'audit_logs'] }

      expect(response).to redirect_to(path)
      expect(flash[:notice]).to eq(I18n.t('super_admin.new_account_modules.update.saved'))
      expect(AccountModules.new_account_names).to eq(kept)
      expect(AccountModules.enabled_names(account.reload)).to eq(AccountModules::DEFAULT_ON)
      expect(AccountModules.enabled_names(Account.create!(name: 'Nova'))).to eq(kept)
    end

    it 'shows the saved choice and keeps it out of the generic installation config form' do
      AccountModules.save_new_account_names!(AccountModules::DEFAULT_ON - %w[ai_agents whatsapp_outbound_calls])

      get path
      expect(saved_config).to be_locked
      expect(saved_config.value.keys).to match_array(AccountModules::NAMES)
      off = page.css('input[name="modules[]"][role=switch]').reject { |box| box['checked'] }
      expect(off.map { |box| box['value'] }).to match_array(%w[ai_agents whatsapp_outbound_calls meta_capi])
    end

    it 'lets every resource start off' do
      patch path, params: { modules: [''] }

      expect(AccountModules.new_account_names).to be_empty
    end

    it 'saves nothing when no switch changed' do
      patch path, params: { modules: ['', *AccountModules::DEFAULT_ON] }

      expect(flash[:notice]).to eq(I18n.t('super_admin.new_account_modules.update.unchanged'))
      expect(saved_config).to be_nil
    end

    it 'records who changed the default, outside the audit logs of the accounts, and shows it' do
      get path
      expect(page.at_css('[data-last-change]')).to be_nil

      expect { patch path, params: { modules: ['', *AccountModules::DEFAULT_ON] } }.not_to change(Audited::Audit, :count)
      patch path, params: { modules: ['', *(AccountModules::DEFAULT_ON - %w[ai_agents]), 'meta_capi'] }

      audit = AccountModules.last_new_account_change
      expect(audit).to have_attributes(auditable_id: saved_config.id, associated_type: nil, associated_id: nil, user_id: super_admin.id)
      expect(audit.audited_changes).to eq('enabled' => %w[meta_capi], 'disabled' => %w[ai_agents], 'super_admin' => super_admin.name)

      get path
      shown = page.at_css('[data-last-change]').text
      expect(shown).to include(super_admin.name, AccountModules.label('meta_capi'), AccountModules.label('ai_agents'))
    end

    it 'applies to an account created in Super Admin' do
      AccountModules.save_new_account_names!(%w[crm_leads])

      post super_admin_accounts_path, params: { account: { name: 'Cliente novo', locale: 'pt_BR', status: 'active' } }

      expect(AccountModules.enabled_names(Account.find_by!(name: 'Cliente novo'))).to eq(%w[crm_leads])
    end

    it 'is linked from the settings overview and marked as current in the settings menu' do
      get super_admin_settings_path
      expect(page.css("a[data-filter-item][href='#{path}']").size).to eq(1)
      expect(page.css("#command-bar a[href='#{path}']").size).to eq(1)

      get path
      current = page.css('a[aria-current="page"]').map { |link| link['href'] }
      expect(current).to include(path)
    end
  end
end

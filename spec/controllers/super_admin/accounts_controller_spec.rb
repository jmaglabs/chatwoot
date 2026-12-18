require 'rails_helper'

RSpec.describe 'Super Admin accounts API', type: :request do
  include ActiveJob::TestHelper

  let!(:super_admin) { create(:super_admin) }
  let!(:account) { create(:account) }

  describe 'GET /super_admin/accounts' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        get '/super_admin/accounts'
        expect(response).to have_http_status(:redirect)
      end
    end

    context 'when it is an authenticated user' do
      it 'shows the list of accounts' do
        sign_in(super_admin, scope: :super_admin)
        get '/super_admin/accounts'
        expect(response).to have_http_status(:success)
        expect(response.body).to include('New account')
        expect(response.body).to include(account.name)
      end
    end
  end

  describe 'PATCH /super_admin/accounts/{account_id}' do
    context 'when it is an authenticated user' do
      it 'updates Captain model overrides without changing unrelated settings' do
        account.update!(
          captain_models: { 'editor' => 'gpt-5.1' },
          keep_pending_on_bot_failure: true
        )
        sign_in(super_admin, scope: :super_admin)

        patch "/super_admin/accounts/#{account.id}",
              params: {
                account: {
                  name: account.name,
                  locale: account.locale,
                  status: account.status,
                  captain_models: {
                    editor: '',
                    assistant: 'gpt-5.2',
                    conversation_completion: 'gpt-5.2'
                  }
                }
              }

        expect(response).to have_http_status(:redirect)
        expect(account.reload.captain_models).to eq(
          'assistant' => 'gpt-5.2',
          'conversation_completion' => 'gpt-5.2'
        )
        expect(account.keep_pending_on_bot_failure).to be true
      end

      context 'with a hidden feature' do
        before { sign_in(super_admin, scope: :super_admin) }

        def update_with_visible_feature
          patch "/super_admin/accounts/#{account.id}",
                params: {
                  account: { name: account.name, locale: account.locale, status: account.status },
                  enabled_features: { feature_labels: true }
                }
        end

        it 'does not offer the Captain features' do
          names = SuperAdmin::AccountFeaturesHelper.partition_features(account.all_features).flat_map(&:keys).to_h

          expect(names).to include('captain_tasks' => 'AI writing tools')
          expect(names.values.grep(/captain/i)).to be_empty
        end

        it 'keeps a hidden feature on when the form is saved' do
          account.enable_features!('mobile_voice_push')

          update_with_visible_feature

          expect(account.reload.feature_enabled?('labels')).to be true
          expect(account.feature_enabled?('mobile_voice_push')).to be true
        end

        it 'keeps a hidden feature off when the form is saved' do
          account.disable_features!('mobile_voice_push')

          update_with_visible_feature

          expect(account.reload.feature_enabled?('mobile_voice_push')).to be false
        end
      end

      it 'rejects invalid Captain model overrides' do
        sign_in(super_admin, scope: :super_admin)
        existing_captain_models = account.captain_models

        patch "/super_admin/accounts/#{account.id}",
              params: {
                account: {
                  name: account.name,
                  locale: account.locale,
                  status: account.status,
                  captain_models: {
                    help_center_query_translation: 'gpt-5.1'
                  }
                }
              }

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.body).to include('not a valid model for help_center_query_translation')
        expect(account.reload.captain_models).to eq(existing_captain_models)
      end
    end
  end

  describe 'account modules' do
    let(:modules_path) { "/super_admin/accounts/#{account.id}/modules" }

    it 'is refused to a visitor who is not signed in' do
      patch modules_path, params: { modules: [''] }

      expect(response).to have_http_status(:redirect)
      expect(account.reload.feature_enabled?('ai_agents')).to be(true)
    end

    context 'when signed in' do
      before { sign_in(super_admin, scope: :super_admin) }

      it 'shows a switch for each module, none of them changed by the features form' do
        account.disable_features!('crm_ads')

        get "/super_admin/accounts/#{account.id}"

        page = Nokogiri::HTML(response.body)
        boxes = page.css('[data-account-modules] input[type=checkbox][name="modules[]"]')
        expect(boxes.map { |box| box['value'] }).to eq(AccountModules::GROUPS.values.flatten)
        expect(page.css('[data-account-module-group]').size).to eq(AccountModules::GROUPS.size)
        expect(boxes.reject { |box| box['checked'] }.map { |box| box['value'] }).to eq(%w[crm_ads meta_capi])
        expect(page.at_css('[data-account-module="support_cases"]').text).to include('Cases')

        patch "/super_admin/accounts/#{account.id}",
              params: { account: { name: account.name, locale: account.locale, status: account.status },
                        enabled_features: { feature_channel_email: true, feature_crm_ads: true } }
        expect(account.reload.feature_enabled?('crm_ads')).to be(false)
        expect(account.feature_enabled?('ai_agents')).to be(true)
      end

      it 'turns modules off without touching other flags and records who did it' do
        account.enable_features!('audit_logs')
        kept = AccountModules::DEFAULT_ON - %w[ai_agents crm_followups]

        expect do
          patch modules_path, params: { modules: ['', *kept] }
        end.to change(Audited::Audit.where(auditable: account, action: 'update'), :count).by(1)

        expect(response).to redirect_to("/super_admin/accounts/#{account.id}")
        expect(AccountModules.enabled_names(account.reload)).to eq(kept)
        expect(account.feature_enabled?('audit_logs')).to be(true)

        audit = Audited::Audit.where(auditable: account).last
        expect(audit.user).to eq(super_admin)
        expect(audit.associated_id).to eq(account.id)
        expect(audit.audited_changes).to eq(
          'modules' => [AccountModules::DEFAULT_ON, kept],
          'enabled' => [], 'disabled' => %w[ai_agents crm_followups],
          'super_admin' => super_admin.name
        )
      end

      it 'turns the modules back on and records which ones' do
        account.disable_features!('ai_agents', 'crm_followups')

        patch modules_path, params: { modules: ['', *AccountModules::NAMES] }

        expect(AccountModules.enabled_names(account.reload)).to eq(AccountModules::NAMES)
        expect(Audited::Audit.where(auditable: account).last.audited_changes['enabled']).to eq(%w[ai_agents crm_followups meta_capi])
      end

      it 'records nothing when no module changed and ignores unknown names' do
        expect do
          patch modules_path, params: { modules: ['', *AccountModules::DEFAULT_ON, 'audit_logs'] }
        end.not_to change(Audited::Audit, :count)

        expect(account.reload.feature_enabled?('audit_logs')).to be(false)
        expect(flash[:notice]).to eq(I18n.t('super_admin.accounts.modules.unchanged'))
      end
    end
  end

  describe 'POST /super_admin/accounts/{account_id}/reset_cache' do
    before do
      create(:label, account: account)
      create(:inbox, account: account)
      create(:team, account: account)
    end

    after do
      Conversations::UnreadCounts::Store.clear_account!(account.id)
    end

    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        post "/super_admin/accounts/#{account.id}/reset_cache"
        expect(response).to have_http_status(:redirect)
      end
    end

    context 'when it is an authenticated user' do
      it 'shows the list of accounts' do
        expect(account.cache_keys.keys).to contain_exactly(:inbox, :label, :team, :canned_response)
        sign_in(super_admin, scope: :super_admin)

        now_timestamp = Time.now.utc.to_i
        post "/super_admin/accounts/#{account.id}/reset_cache"
        expect(response).to have_http_status(:redirect)
        expect(flash[:notice]).to eq('Cache keys cleared')

        range = now_timestamp..(now_timestamp + 10)
        expect(account.reload.cache_keys.values.all? { |v| range.cover?(v.to_i) }).to be(true)
      end

      it 'clears conversation unread count cache' do
        inbox = account.inboxes.first
        store = Conversations::UnreadCounts::Store
        inbox_key = store.inbox_key(account.id, inbox.id)
        store.mark_base_ready!(account.id)
        store.add_base_membership(account_id: account.id, inbox_id: inbox.id, label_ids: [], conversation_id: 1)

        sign_in(super_admin, scope: :super_admin)
        post "/super_admin/accounts/#{account.id}/reset_cache"

        expect(response).to have_http_status(:redirect)
        expect(store.base_ready?(account.id)).to be(false)
        expect(store.counts_for_keys([inbox_key])).to eq(inbox_key => 0)
      end
    end
  end

  describe 'DELETE /super_admin/accounts/{account_id}' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        delete "/super_admin/accounts/#{account.id}"
        expect(response).to have_http_status(:redirect)
      end
    end

    context 'when it is an authenticated user' do
      it 'Deletes the account' do
        total_accounts = Account.count
        sign_in(super_admin, scope: :super_admin)

        perform_enqueued_jobs(only: DeleteObjectJob) do
          delete "/super_admin/accounts/#{account.id}"
        end

        expect(Account.count).to eq(total_accounts - 1)
      end
    end
  end
end

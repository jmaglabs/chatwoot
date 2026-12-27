# frozen_string_literal: true

# The main AI of an account (Crm::Ai::AccountChain), with no reserve: the Equipe de IA and AI
# without an agent use it. Takes the account's key of the provider, or creates one; needs the
# 'with CRM AI account key encryption' shared context and the account's CrmAiSetting.
module CrmAiMainAi
  def choose_main_ai(account, provider = 'openai', model = 'gpt-6-luna')
    key = CrmAiProviderKey.order(:id).find_by(account_id: account.id, provider: provider) ||
          create(:crm_ai_provider_key, account: account, provider: provider)
    CrmAiSetting.find_by!(account_id: account.id).update!(ai_chain: [{ provider: provider, key_id: key.id, model: model }])
  end
end

RSpec.configure { |config| config.include CrmAiMainAi }

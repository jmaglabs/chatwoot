require 'rails_helper'

RSpec.describe AccountModules do
  let(:account) { create(:account) }
  let(:new_modules) do
    %w[ai_agents crm_funnels crm_leads crm_ads whatsapp_calls whatsapp_flows conversation_pdf_export support_cases
       crm_followups new_reports meta_capi]
  end

  describe 'registry' do
    it 'lists the modules marked in features.yml, agent_bots reused and the new ones at the end of feature_flags_ext_1' do
      expect(described_class::NAMES).to eq(['agent_bots', *new_modules])

      features = Featurable::FEATURE_LIST.index_by { |feature| feature['name'] }
      expect(features['agent_bots']['column']).to be_nil
      expect(new_modules.map { |name| features[name]['column'] }).to all(eq('feature_flags_ext_1'))
      expect((described_class::NAMES - ['meta_capi']).map { |name| features[name]['enabled'] }).to all(be(true))
      expect(features['meta_capi']['enabled']).to be(false)

      ext_flags = Featurable::FEATURE_LIST.select { |feature| feature['column'] == 'feature_flags_ext_1' }.pluck('name')
      expect(ext_flags.last(new_modules.size)).to eq(new_modules)
    end

    it 'has a name and a description in English and Portuguese for every module' do
      locales = %i[en pt_BR]
      described_class::NAMES.each do |name|
        locales.each do |locale|
          expect(I18n.exists?("account_modules.#{name}.name", locale)).to be(true), "#{locale} #{name}"
          expect(I18n.exists?("account_modules.#{name}.description", locale)).to be(true), "#{locale} #{name}"
        end
      end
      expect(described_class.label('support_cases', locale: :pt_BR)).to eq('Casos')
    end

    it 'maps queued outbound sources to their module' do
      expect(described_class.outbound_module('followup')).to eq('crm_followups')
      expect(described_class.outbound_module('ai_agent')).to eq('ai_agents')
      expect(described_class.outbound_module('lead_source')).to eq('crm_leads')
      expect(described_class.outbound_module('campaign')).to be_nil
    end
  end

  describe '.enabled?' do
    it 'follows the account flag and refuses unknown names' do
      expect(described_class.enabled?(account, 'crm_ads')).to be(true)

      account.disable_features!('crm_ads')
      expect(described_class.enabled?(account.reload, 'crm_ads')).to be(false)
      expect(described_class.enabled_for?(account.id, 'crm_ads')).to be(false)
      expect(described_class.enabled_names(account)).not_to include('crm_ads')
      expect(described_class.enabled?(nil, 'crm_ads')).to be(false)
      expect { described_class.enabled?(account, 'channel_email') }.to raise_error(ArgumentError)
    end
  end

  describe 'new accounts' do
    it 'get every module but meta_capi from ACCOUNT_LEVEL_FEATURE_DEFAULTS, also when the defaults predate the modules' do
      old_defaults = Featurable::FEATURE_LIST.reject { |feature| described_class::NAMES.include?(feature['name']) }
      InstallationConfig.create!(name: 'ACCOUNT_LEVEL_FEATURE_DEFAULTS', value: old_defaults, locked: true)

      ConfigLoader.new.process({ reconcile_only_new: true })

      fresh = Account.create!(name: 'Conta nova')
      expect(described_class.enabled_names(fresh)).to eq(described_class::DEFAULT_ON)
      expect(described_class::DEFAULT_ON).to eq(described_class::NAMES - ['meta_capi'])
    end
  end
end

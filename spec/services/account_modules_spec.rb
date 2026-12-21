require 'rails_helper'

RSpec.describe AccountModules do
  let(:account) { create(:account) }
  let(:new_modules) do
    %w[ai_agents crm_funnels crm_leads crm_ads whatsapp_calls whatsapp_flows conversation_pdf_export support_cases
       crm_followups new_reports meta_capi]
  end
  let(:resources) do
    %w[channel_whatsapp_cloud channel_whatsapp_waha channel_whatsapp_embedded webmail channel_telegram channel_line channel_sms
       channel_api channel_twilio whatsapp_outbound_calls crm_campaigns inbox_hub external_contact_lookup chatbots]
  end
  let(:core_modules) do
    %w[channel_email channel_facebook help_center macros automations integrations channel_website campaigns reports
       channel_instagram companies channel_tiktok data_import api_and_webhooks]
  end

  describe 'registry' do
    it 'lists the modules marked in features.yml' do
      expect(described_class::NAMES).to contain_exactly('agent_bots', *core_modules, *new_modules, *resources)

      features = Featurable::FEATURE_LIST.index_by { |feature| feature['name'] }
      expect(features['agent_bots']['column']).to be_nil
      expect((described_class::NAMES - ['meta_capi']).map { |name| features[name]['enabled'] }).to all(be(true))
      expect(features['meta_capi']['enabled']).to be(false)
      expect(features['audit_logs']['module']).to be_nil
    end

    it 'appends the account resources at the end of feature_flags_ext_1 to keep the bit order' do
      ext_flags = Featurable::FEATURE_LIST.select { |feature| feature['column'] == 'feature_flags_ext_1' }.pluck('name')
      expect(ext_flags.last(resources.size + new_modules.size)).to eq(new_modules + resources)
      expect(ext_flags.size).to be <= 63
    end

    it 'puts every module in exactly one Super Admin group' do
      grouped = described_class::GROUPS.values.flatten
      expect(grouped).to match_array(described_class::NAMES)
      expect(grouped.uniq.size).to eq(grouped.size)
      described_class::GROUPS.each_key do |group|
        %i[en pt_BR].each do |locale|
          expect(I18n.exists?("super_admin.accounts.modules.groups.#{group}", locale)).to be(true), "#{locale} #{group}"
        end
      end
    end

    {
      %w[whatsapp waha] => 'channel_whatsapp_waha',
      %w[whatsapp evolution] => 'channel_whatsapp_waha',
      %w[whatsapp uazapi] => 'channel_whatsapp_waha',
      %w[whatsapp zapi] => 'channel_whatsapp_waha',
      %w[whatsapp whatsapp_cloud] => 'channel_whatsapp_cloud',
      ['whatsapp', nil] => 'channel_whatsapp_cloud',
      ['api'] => 'channel_api',
      ['web_widget'] => 'channel_website',
      ['email'] => 'channel_email',
      ['telegram'] => 'channel_telegram',
      ['line'] => 'channel_line',
      ['sms'] => 'channel_sms',
      ['twilio_voice'] => 'channel_twilio',
      ['unknown'] => nil
    }.each do |args, resource|
      it "maps the inbox channel #{args.compact.join(' / ')} to #{resource.inspect}" do
        expect(described_class.channel_module(*args)).to eq(resource)
      end
    end

    it 'maps channels only to known modules' do
      (described_class::CHANNEL_TYPES.values + described_class::WHATSAPP_PROVIDERS.values).each do |name|
        expect(described_class::NAMES).to include(name)
      end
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
      expect(described_class.outbound_module('chatbot')).to eq('chatbots')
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
      expect { described_class.enabled?(account, 'audit_logs') }.to raise_error(ArgumentError)
    end
  end

  describe 'new accounts' do
    it 'get every module but meta_capi from ACCOUNT_LEVEL_FEATURE_DEFAULTS, also when the defaults predate the modules' do
      old_defaults = Featurable::FEATURE_LIST.reject { |feature| described_class::NAMES.include?(feature['name']) }
      InstallationConfig.find_or_initialize_by(name: 'ACCOUNT_LEVEL_FEATURE_DEFAULTS').update!(value: old_defaults, locked: true)

      ConfigLoader.new.process({ reconcile_only_new: true })

      fresh = Account.create!(name: 'Conta nova')
      expect(described_class.enabled_names(fresh)).to eq(described_class::DEFAULT_ON)
      expect(described_class::DEFAULT_ON).to eq(described_class::NAMES - ['meta_capi'])
    end

    context 'with a choice saved in Super Admin' do
      before { ConfigLoader.new.process({ reconcile_only_new: true }) }

      it 'starts with exactly the chosen modules, keeps the other features and leaves existing accounts alone' do
        existing = Account.create!(name: 'Conta antiga')
        other_flags = existing.enabled_features.keys - described_class::NAMES
        chosen = described_class::NAMES - %w[crm_ads whatsapp_outbound_calls]

        described_class.save_new_account_names!(chosen)

        fresh = Account.create!(name: 'Conta nova')
        expect(described_class.enabled_names(fresh.reload)).to eq(chosen)
        expect(fresh.enabled_features.keys - described_class::NAMES).to eq(other_flags)
        expect(described_class.enabled_names(existing.reload)).to eq(described_class::DEFAULT_ON)
      end

      it 'does not apply the choice again when an account is saved later' do
        described_class.save_new_account_names!([])
        fresh = Account.create!(name: 'Conta nova')
        fresh.enable_features!('crm_ads')

        fresh.update!(name: 'Conta renomeada')

        expect(described_class.enabled_names(fresh.reload)).to eq(%w[crm_ads])
      end

      it 'follows the feature defaults for a module created after the choice was saved' do
        choices = described_class::NAMES.index_with(false).except('crm_ads', 'meta_capi')
        InstallationConfig.create!(name: described_class::NEW_ACCOUNT_CONFIG, value: choices)

        expect(described_class.new_account_names).to eq(%w[crm_ads])
        expect(described_class.enabled_names(Account.create!(name: 'Conta nova'))).to eq(%w[crm_ads])
      end

      it 'ignores a value that is not a list of choices and names that are not modules' do
        config = InstallationConfig.create!(name: described_class::NEW_ACCOUNT_CONFIG, value: 'texto')
        expect(described_class.new_account_names).to eq(described_class::DEFAULT_ON)

        config.update!(value: { 'audit_logs' => true, 'crm_ads' => false })
        fresh = Account.create!(name: 'Conta nova')
        expect(fresh.feature_enabled?('audit_logs')).to be(false)
        expect(described_class.enabled_names(fresh)).to eq(described_class::DEFAULT_ON - ['crm_ads'])
      end

      it 'survives the config reload of a deploy' do
        described_class.save_new_account_names!(%w[crm_leads])

        ConfigLoader.new.process({ reconcile_only_new: false })

        expect(described_class.new_account_names).to eq(%w[crm_leads])
      end
    end
  end
end

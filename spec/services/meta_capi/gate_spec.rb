require 'rails_helper'

RSpec.describe MetaCapi::Gate do
  # Created before the specs below hide or stub AccountModules (the account factory uses it).
  let!(:account) { create(:account) }
  let(:modules) do
    Module.new do
      def self.enabled?(_account, _name)
        true
      end
    end
  end

  it 'is off without an account' do
    expect(described_class.module_on?(nil)).to be(false)
  end

  it 'is off by default while there is no module list' do
    hide_const('AccountModules')

    expect(described_class.module_on?(account)).to be(false)
  end

  it 'is off while the module list does not have it' do
    stub_const('AccountModules', modules)
    stub_const('AccountModules::NAMES', %w[crm_funnels])
    allow(AccountModules).to receive(:enabled?).and_return(true)

    expect(described_class.module_on?(account)).to be(false)
    expect(AccountModules).not_to have_received(:enabled?)
  end

  it 'follows the Super Admin module when the module list has it' do
    stub_const('AccountModules', modules)
    stub_const('AccountModules::NAMES', %w[meta_capi])
    allow(AccountModules).to receive(:enabled?).with(account, 'meta_capi').and_return(false)

    expect(described_class.module_on?(account)).to be(false)

    allow(AccountModules).to receive(:enabled?).with(account, 'meta_capi').and_return(true)

    expect(described_class.module_on?(account)).to be(true)
  end
end

require 'rails_helper'

RSpec.describe CrmAd do
  it 'knows the network from the host of the link' do
    expect(described_class.platform_for('https://www.instagram.com/p/x')).to eq('instagram')
    expect(described_class.platform_for('https://ig.me/x')).to eq('instagram')
    expect(described_class.platform_for('https://fb.me/x')).to eq('facebook')
    expect(described_class.platform_for('https://m.facebook.com/x')).to eq('facebook')
    expect(described_class.platform_for('https://notfacebook.com/x')).to be_nil
    expect(described_class.platform_for('nada')).to be_nil
  end
end

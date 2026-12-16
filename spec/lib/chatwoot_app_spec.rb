require 'rails_helper'

RSpec.describe ChatwootApp do
  describe 'edition checks' do
    it 'always reports the Community edition' do
      expect(described_class.enterprise?).to be(false)
      expect(described_class.chatwoot_cloud?).to be(false)
      expect(described_class.self_hosted_enterprise?).to be(false)
      expect(described_class.self_hosted_paid?).to be(false)
      expect(described_class.advanced_search_allowed?).to be(false)
    end
  end
end

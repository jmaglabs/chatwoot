require 'rails_helper'

RSpec.describe GoogleBusinessProfile do
  let(:connection) { create(:google_business_connection, :connected) }
  let!(:profile) { create(:google_business_profile, google_business_connection: connection) }

  describe '#leave!' do
    it 'removes only this profile, and its login with the last one' do
      other = create(:google_business_profile, google_business_connection: connection)
      kept = create(:google_business_review, google_business_profile: other)
      create(:google_business_review, google_business_profile: profile)
      elsewhere = create(:google_business_connection, :connected, account: connection.account)

      profile.leave!
      expect(described_class.all).to eq([other])
      expect(GoogleBusinessReview.all).to eq([kept])
      expect(connection.reload.refresh_token).to eq('fake-refresh-token')

      other.leave!
      expect(GoogleBusinessConnection.all).to eq([elsewhere])
    end
  end
end

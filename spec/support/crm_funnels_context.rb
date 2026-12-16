# People used by the CRM funnel request specs: an admin, an agent who is a
# member of the funnel, an agent who is not, and an admin of another account.
RSpec.shared_context 'with crm funnel users' do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:member) { create(:user, account: account, role: :agent) }
  let(:outsider) { create(:user, account: account, role: :agent) }
  let(:other_admin) { create(:user, account: create(:account), role: :administrator) }
  let(:funnel) { create(:crm_funnel, :with_stages, account: account) }
  let(:crm_path) { "/api/v1/accounts/#{account.id}/crm" }

  before { create(:crm_funnel_member, funnel: funnel, user: member) }
end

require 'rails_helper'

RSpec.describe Crm::AiTeam::Decision do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:thread) { CrmAiTeamThread.create!(account: account, user: admin) }
  let(:leads) do
    [{ 'name' => '[TESTE] Clínica 1', 'phone' => '+5521966777001', 'website' => 'https://clinica1.example' },
     { 'name' => '[TESTE] Clínica 2', 'phone' => '+5521966777002' }]
  end
  let(:activity) do
    CrmAiTeamActivity.create!(account: account, agent_kind: 'prospector', kind: 'proposal', status: 'proposed', user: admin,
                              thread_id: thread.id, summary: 'Ache clínicas', payload: { query: 'clínicas em Niterói', leads: leads })
  end

  def account_user(user)
    user.account_users.find_by(account: account)
  end

  it 'creates the leads on approval, once, and marks the buttons of the chat' do
    message = thread.messages.create!(account: account, role: 'assistant', agent_kind: 'prospector', content: 'Encontrei',
                                      actions: [{ type: 'approve', label: 'Criar', activity_id: activity.id }, { type: 'list', items: [] }])

    described_class.new(activity, account_user(admin)).approve!

    expect(activity.reload).to have_attributes(status: 'approved', decided_by: admin)
    expect(activity.result).to include('created' => 2)
    expect(Contact.where(account: account, contact_type: :lead).count).to eq(2)
    expect(message.reload.actions.first).to include('decision' => 'approved')
    expect(message.actions.second).not_to have_key('decision')
    expect { described_class.new(activity, account_user(admin)).approve! }.to raise_error(described_class::AlreadyDecided)
    expect(Contact.where(account: account).count).to eq(2)
  end

  it 'leaves out a phone that became a contact after the proposal' do
    create(:contact, account: account, phone_number: '+5521966777002')

    described_class.new(activity, account_user(admin)).approve!

    expect(activity.reload.result).to include('created' => 1, 'skipped' => { 'existing' => 1 })
  end

  it 'discards without creating anything' do
    described_class.new(activity, account_user(admin)).reject!

    expect(activity.reload).to have_attributes(status: 'rejected', decided_by: admin)
    expect(Contact.where(account: account).count).to eq(0)
  end

  it 'lets only who asked or an administrator decide, with the agent on' do
    expect { described_class.new(activity, account_user(agent)).approve! }.to raise_error(described_class::NotAllowed)

    CrmAiTeamAgent.create!(account: account, kind: 'prospector', enabled: false)
    expect { described_class.new(activity, account_user(admin)).approve! }.to raise_error(described_class::NotAllowed)
    expect(activity.reload.status).to eq('proposed')
  end
end

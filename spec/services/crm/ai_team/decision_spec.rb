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

  context 'with the Qualificador' do
    let(:lead) do
      create(:contact, account: account, name: '[TESTE] Clínica', contact_type: :lead, phone_number: '+5521966777001',
                       additional_attributes: { 'qualifier' => { 'score' => 90, 'temperature' => 'hot' } })
    end
    let(:channel) do
      create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
    end
    let(:template) do
      { 'name' => 'primeiro_contato', 'language' => 'pt_BR', 'status' => 'APPROVED', 'category' => 'MARKETING',
        'components' => [{ 'type' => 'BODY', 'text' => 'Olá {{1}}!' },
                         { 'type' => 'BUTTONS', 'buttons' => [{ 'type' => 'QUICK_REPLY', 'text' => 'Não quero receber' }] }] }
    end

    def proposal(payload)
      CrmAiTeamActivity.create!(account: account, agent_kind: 'qualifier', kind: 'proposal', status: 'proposed', user: admin,
                                thread_id: thread.id, summary: 'Qualificador', payload: payload)
    end

    it 'saves the scores on approval' do
      activity = proposal(action: 'qualify', leads: [{ contact_id: lead.id, score: 75, temperature: 'hot', summary: 'Ok' }])

      described_class.new(activity, account_user(admin)).approve!

      expect(activity.reload.result).to include('qualified' => 1, 'notice' => I18n.t('crm_ai_team.qualifier.saved', count: 1))
      expect(lead.reload.additional_attributes.dig('qualifier', 'score')).to eq(75)
    end

    it 'queues the first contact on approval, sent by who approved' do
      channel.update_columns(message_templates: [template]) # rubocop:disable Rails/SkipsModelValidations
      entry = { 'inbox_id' => channel.inbox.id, 'name' => 'primeiro_contato', 'language' => 'pt_BR' }
      activity = proposal(action: 'first_contact', template: entry, leads: [{ contact_id: lead.id }])

      described_class.new(activity, account_user(admin)).approve!

      expect(activity.reload.result).to include('queued' => 1)
      expect(CrmOutboundMessage.find_by!(account_id: account.id)).to have_attributes(source_type: 'ai_team', sender_id: admin.id)
    end

    context 'when who asked is not an administrator' do
      let(:entry) { { 'inbox_id' => channel.inbox.id, 'name' => 'primeiro_contato', 'language' => 'pt_BR' } }

      def from_agent(payload)
        proposal(payload).tap { |activity| activity.update!(user: agent) }
      end

      def give_campaigns
        role = create(:custom_role, account: account, permissions: %w[conversation_manage contact_view contact_edit])
        role.update_columns(permissions: role.permissions + %w[campaign_manage]) # rubocop:disable Rails/SkipsModelValidations
        account_user(agent).update!(custom_role: role)
      end

      before { channel.update_columns(message_templates: [template]) } # rubocop:disable Rails/SkipsModelValidations

      it 'refuses the first contact without campaign_manage, but still saves the scores' do
        create(:inbox_member, user: agent, inbox: channel.inbox)
        activity = from_agent(action: 'first_contact', template: entry, leads: [{ contact_id: lead.id }])
        scores = from_agent(action: 'qualify', leads: [{ contact_id: lead.id, score: 75, temperature: 'hot' }])

        expect { described_class.new(activity, account_user(agent)).approve! }.to raise_error(described_class::NotAllowed)
        expect(activity.reload).to be_proposed
        expect(CrmOutboundMessage.count).to eq(0)
        expect(described_class.new(scores, account_user(agent)).approve!.status).to eq('approved')
      end

      it 'sends nothing from an inbox the person with campaign_manage is not a member of' do
        give_campaigns
        activity = from_agent(action: 'first_contact', template: entry, leads: [{ contact_id: lead.id }])

        described_class.new(activity, account_user(agent)).approve!

        expect(activity.reload.result).to include('queued' => 0, 'skipped' => { 'template' => 1 })
        expect(CrmOutboundMessage.count).to eq(0)
      end

      it 'sends with campaign_manage from an inbox of the person' do
        give_campaigns
        create(:inbox_member, user: agent, inbox: channel.inbox)
        activity = from_agent(action: 'first_contact', template: entry, leads: [{ contact_id: lead.id }])

        described_class.new(activity, account_user(agent)).approve!

        expect(activity.reload.result).to include('queued' => 1)
      end
    end

    it 'sends nothing when the template stopped being approved' do
      channel.update_columns(message_templates: [template.merge('status' => 'REJECTED')]) # rubocop:disable Rails/SkipsModelValidations
      entry = { 'inbox_id' => channel.inbox.id, 'name' => 'primeiro_contato', 'language' => 'pt_BR' }
      activity = proposal(action: 'first_contact', template: entry, leads: [{ contact_id: lead.id }])

      described_class.new(activity, account_user(admin)).approve!

      expect(activity.reload.result).to include('queued' => 0, 'skipped' => { 'template' => 1 })
      expect(CrmOutboundMessage.count).to eq(0)
    end
  end
end

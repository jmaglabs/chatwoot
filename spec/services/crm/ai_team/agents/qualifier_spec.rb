require 'rails_helper'

# The AI is a double and the sites are simulated with WebMock: no paid call, nothing sent.
RSpec.describe Crm::AiTeam::Agents::Qualifier do
  let(:account) { create(:account) }
  let(:user) { create(:user, account: account, role: :administrator) }
  let(:client) { instance_double(Crm::Ai::Client) }
  let(:ai_answer) do
    { score: 81, segment: 'Odontologia', summary: 'Clínica com implantes.', reason: 'Atende o perfil.' }.to_json
  end

  def lead(name, website: nil, origin: nil, **attributes)
    contact = create(:contact, account: account, name: name, contact_type: :lead, phone_number: attributes.delete(:phone),
                               additional_attributes: { 'website' => website }.compact.merge(attributes))
    CrmLeadMark.create!(account: account, contact: contact, active: true, origin: origin, marked_at: Time.current) if origin
    contact
  end

  def answer(text)
    described_class.new(account: account, user: user).answer(text, history: [])
  end

  before do
    allow(Crm::AiTeam).to receive_messages(client: client, provider_for: instance_double(Crm::Ai::AccountProvider))
    allow(client).to receive_messages(blocked_reason: nil, chat: Crm::Ai::Result.success(content: ai_answer, usage: nil))
    allow(Resolv).to receive(:getaddresses).and_call_original
    allow(Resolv).to receive(:getaddresses).with('clinica.example').and_return(['93.184.216.34'])
    stub_request(:get, 'https://clinica.example/')
      .to_return(status: 200, headers: { 'Content-Type' => 'text/html' },
                 body: '<html><head><title>Clínica Sorriso</title></head><body><p>Implantes em Niterói</p></body></html>')
  end

  describe 'qualifying' do
    it 'proposes on "Só sugere", the Prospector leads first, writing nothing' do
      lead('[TESTE] Antigo', origin: 'manual')
      found = lead('[TESTE] Clínica Sorriso', website: 'clinica.example', origin: 'prospector')

      reply = answer('Qualifique 10 leads novos')

      expect(reply).to have_attributes(status: 'ok', activity_kind: 'proposal', activity_status: 'proposed')
      expect(reply.payload[:leads].first).to include('contact_id' => found.id, 'score' => 81, 'temperature' => 'hot', 'site_read' => true)
      expect(reply.actions.pluck(:type)).to eq(%w[approve list reject])
      expect(reply.content).to include('Clínica Sorriso').and include('81/100')
      expect(found.reload.additional_attributes).not_to have_key('qualifier')
      expect(client).to have_received(:chat).twice
      expect(client).to have_received(:chat).with(hash_including(prompt: include('Implantes em Niterói'))).once
    end

    it 'adds the custom instructions of an administrator to the scoring' do
      CrmAiTeamAgent.create!(account: account, kind: 'qualifier', custom_instructions: 'Clínicas sem site valem menos.')
      lead('[TESTE] Clínica Sorriso', website: 'clinica.example', origin: 'prospector')

      answer('Qualifique 10 leads novos')

      expect(client).to have_received(:chat).with(hash_including(system: include('Clínicas sem site valem menos.'))).at_least(:once)
    end

    it 'saves alone on "Automático" within the limits and offers the first contact' do
      CrmAiTeamAgent.create!(account: account, kind: 'qualifier', autonomy: 'auto', daily_limit: 5, monthly_limit: 10)
      found = lead('[TESTE] Clínica Sorriso', website: 'clinica.example')

      reply = answer('Qualifique os leads')

      expect(reply).to have_attributes(activity_kind: 'action', activity_status: 'done')
      expect(reply.result).to include('qualified' => 1)
      expect(found.reload.additional_attributes['qualifier']).to include('score' => 81, 'segment' => 'Odontologia')
      expect(reply.actions.pluck(:type)).to eq(%w[list ask link])
      expect(CrmOutboundMessage.count).to eq(0)
    end

    it 'proposes when saving would pass the daily limit' do
      CrmAiTeamAgent.create!(account: account, kind: 'qualifier', autonomy: 'auto', daily_limit: 1)
      lead('[TESTE] Um')
      lead('[TESTE] Dois')

      expect(answer('Qualifique os leads')).to have_attributes(activity_kind: 'proposal')
    end

    it 'says how to set the AI up when the account has none, calling nothing' do
      allow(Crm::AiTeam).to receive(:provider_for).and_return(nil)
      lead('[TESTE] Um')

      reply = answer('Qualifique os leads')

      expect(reply).to have_attributes(status: 'blocked', error_code: 'provider_missing')
      expect(reply.actions).to eq([{ type: 'link', label: I18n.t('crm_ai_team.qualifier.actions.open_settings'), route: 'settings_ai' }])
      expect(client).not_to have_received(:chat)
    end

    it 'stops at the first lead over the budget' do
      allow(client).to receive(:chat).and_return(Crm::Ai::Result.failure('over_budget', usage: nil))
      lead('[TESTE] Um')
      lead('[TESTE] Dois')

      expect(answer('Qualifique os leads')).to have_attributes(status: 'error')
      expect(client).to have_received(:chat).once
    end

    it 'tells when there is no lead left to qualify' do
      expect(answer('Qualifique os leads').content).to eq(I18n.t('crm_ai_team.qualifier.none_to_qualify'))
    end
  end

  describe 'first contact' do
    let(:buttons) { [{ 'type' => 'BUTTONS', 'buttons' => [{ 'type' => 'QUICK_REPLY', 'text' => 'Não quero receber' }] }] }

    def whatsapp_with(templates)
      channel = create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false,
                                          validate_provider_config: false)
      channel.update_columns(message_templates: templates) # rubocop:disable Rails/SkipsModelValidations
    end

    it 'points to the inboxes when no template offers a way out' do
      whatsapp_with([{ 'name' => 'oi', 'language' => 'pt_BR', 'status' => 'APPROVED', 'category' => 'MARKETING',
                       'components' => [{ 'type' => 'BODY', 'text' => 'Oi!' }] }])

      reply = answer('Prepare o primeiro contato com os leads quentes')

      expect(reply.content).to eq(I18n.t('crm_ai_team.qualifier.first_contact.no_template'))
      expect(reply.actions.first).to include(route: 'settings_inbox_list')
    end

    context 'when the person is not an administrator' do
      let(:user) { create(:user, account: account, role: :agent) }
      let(:template) do
        { 'name' => 'primeiro_contato', 'language' => 'pt_BR', 'status' => 'APPROVED', 'category' => 'MARKETING',
          'components' => [{ 'type' => 'BODY', 'text' => 'Olá {{1}}!' }] + buttons }
      end

      def give_role(permissions)
        role = create(:custom_role, account: account, permissions: %w[conversation_manage contact_view contact_edit])
        role.update_columns(permissions: permissions) # rubocop:disable Rails/SkipsModelValidations
        user.account_users.find_by(account: account).update!(custom_role: role)
      end

      before do
        whatsapp_with([template])
        create(:inbox_member, user: user, inbox: Inbox.find_by!(account: account))
        lead('[TESTE] Quente', :phone => '+5521966777001', 'qualifier' => { 'score' => 90, 'temperature' => 'hot' })
      end

      it 'does not prepare it for an agent nor for a role that only sees and edits contacts' do
        expect(answer('Prepare o primeiro contato').content).to eq(I18n.t('crm_ai_team.qualifier.first_contact.not_allowed'))

        give_role(%w[conversation_manage contact_view contact_edit])

        reply = answer('Prepare o primeiro contato')
        expect(reply.content).to eq(I18n.t('crm_ai_team.qualifier.first_contact.not_allowed'))
        expect(reply.activity_kind).to be_nil
      end

      it 'prepares it for a role with campaign_manage, only with the templates of their inboxes' do
        give_role(%w[conversation_manage contact_view contact_edit campaign_manage])

        expect(answer('Prepare o primeiro contato').payload[:template]).to include('name' => 'primeiro_contato')

        InboxMember.where(user: user).delete_all

        expect(answer('Prepare o primeiro contato').content).to eq(I18n.t('crm_ai_team.qualifier.first_contact.no_template_member'))
      end
    end

    it 'always proposes, even on "Automático", and sends nothing before the approval' do
      CrmAiTeamAgent.create!(account: account, kind: 'qualifier', autonomy: 'auto')
      whatsapp_with([{ 'name' => 'primeiro_contato', 'language' => 'pt_BR', 'status' => 'APPROVED', 'category' => 'MARKETING',
                       'components' => [{ 'type' => 'BODY', 'text' => 'Olá {{1}}!' }] + buttons }])
      hot = lead('[TESTE] Quente', :phone => '+5521966777001', 'qualifier' => { 'score' => 90, 'temperature' => 'hot' })

      reply = answer('Prepare o primeiro contato com os leads quentes')

      expect(reply).to have_attributes(activity_kind: 'proposal', activity_status: 'proposed')
      expect(reply.payload).to include(action: 'first_contact')
      expect(reply.payload[:template]).to include('name' => 'primeiro_contato')
      expect(reply.payload[:leads].pluck('contact_id')).to eq([hot.id])
      expect(reply.content).to include('> Olá \[TESTE\] Quente!')
      expect(Conversation.count).to eq(0)
      expect(CrmOutboundMessage.count).to eq(0)
    end
  end
end

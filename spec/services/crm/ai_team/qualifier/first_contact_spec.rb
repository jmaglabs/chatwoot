require 'rails_helper'

# Nothing goes out: the messages only reach the outbound queue (no job runs).
RSpec.describe Crm::AiTeam::Qualifier::FirstContact do
  subject(:first_contact) { described_class.new(account) }

  let(:account) { create(:account) }
  let(:user) { create(:user, account: account, role: :administrator) }
  let(:channel) { create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:template) do
    { 'inbox_id' => channel.inbox.id, 'name' => 'primeiro_contato', 'language' => 'pt_BR', 'category' => 'MARKETING',
      'body' => 'Olá {{1}}! Responda SAIR para não receber mais.', 'variable' => '1' }
  end

  def lead(name, score:, temperature:, phone: nil, **extra)
    create(:contact, account: account, name: name, contact_type: :lead, phone_number: phone,
                     additional_attributes: { 'qualifier' => { 'score' => score, 'temperature' => temperature }.merge(extra) })
  end

  before { ActiveJob::Base.queue_adapter = :test }

  describe '#candidates' do
    it 'keeps hot and warm leads by score, leaving out the contacted, blocked and those with a conversation' do
      warm = lead('[TESTE] Morna', score: 55, temperature: 'warm', phone: '+5521966777001')
      hot = lead('[TESTE] Quente', score: 90, temperature: 'hot', phone: '+5521966777002')
      lead('[TESTE] Fria', score: 10, temperature: 'cold', phone: '+5521966777003')
      lead('[TESTE] Sem telefone', score: 95, temperature: 'hot')
      lead('[TESTE] Já contatada', :score => 95, :temperature => 'hot', :phone => '+5521966777004', 'first_contact_at' => '2026-12-01T10:00:00Z')
      ContactBlacklist.add!(lead('[TESTE] Bloqueada', score: 95, temperature: 'hot', phone: '+5521966777005'))
      talking = lead('[TESTE] Conversando', score: 95, temperature: 'hot', phone: '+5521966777006')
      create(:conversation, account: account, contact: talking)

      expect(first_contact.candidates(temperatures: [], limit: 10).pluck('contact_id')).to eq([hot.id, warm.id])
      expect(first_contact.candidates(temperatures: %w[cold], limit: 10).pluck('name')).to eq(['[TESTE] Fria'])
      expect(first_contact.candidates(temperatures: [], limit: 1).first).to include('score' => 90, 'temperature' => 'hot')
    end
  end

  describe '#send!' do
    let!(:hot) { lead('[TESTE] Clínica Sorriso', score: 90, temperature: 'hot', phone: '+5521966777002') }

    def account_user_of(person)
      person.account_users.find_by(account: account)
    end

    it 'sends nothing for someone without the permission of the campaigns, even a member of the inbox' do
      agent = create(:user, account: account, role: :agent)
      create(:inbox_member, user: agent, inbox: channel.inbox)

      expect(first_contact.send!(template, [{ 'contact_id' => hot.id }], sender: agent))
        .to eq('queued' => 0, 'skipped' => { 'not_allowed' => 1 })
      expect(CrmOutboundMessage.count).to eq(0)
    end

    it 'sends nothing from an inbox the person with campaign_manage is not a member of' do
      agent = create(:user, account: account, role: :agent)
      role = create(:custom_role, account: account, permissions: %w[conversation_manage contact_view contact_edit])
      role.update_columns(permissions: role.permissions + %w[campaign_manage]) # rubocop:disable Rails/SkipsModelValidations
      account_user_of(agent).update!(custom_role: role)

      expect(first_contact.send!(template, [{ 'contact_id' => hot.id }], sender: agent))
        .to eq('queued' => 0, 'skipped' => { 'template' => 1 })

      create(:inbox_member, user: agent, inbox: channel.inbox)

      expect(first_contact.send!(template, [{ 'contact_id' => hot.id }], sender: agent)).to include('queued' => 1)
    end

    it 'skips a lead whose number another contact holds in the inbox, and queues the rest of the batch' do
      other = lead('[TESTE] Outra', score: 80, temperature: 'hot', phone: '+5521966777007')
      create(:contact_inbox, inbox: channel.inbox, contact: create(:contact, account: account), source_id: '5521966777002')

      result = first_contact.send!(template, [{ 'contact_id' => hot.id }, { 'contact_id' => other.id }], sender: user)

      expect(result).to include('queued' => 1, 'skipped' => { 'invalid' => 1 })
    end

    it 'opens the conversation, queues the template and marks the lead as contacted' do
      result = first_contact.send!(template, [{ 'contact_id' => hot.id }], sender: user)

      conversation = Conversation.find_by!(account: account, contact: hot)
      row = CrmOutboundMessage.find_by!(conversation: conversation)
      expect(result).to eq('queued' => 1, 'conversation_ids' => [conversation.display_id], 'skipped' => {})
      expect(conversation.inbox).to eq(channel.inbox)
      expect(row).to have_attributes(source_type: 'ai_team', status: 'queued',
                                     content: 'Olá [TESTE] Clínica Sorriso! Responda SAIR para não receber mais.')
      expect(row.payload['template_params']).to include('name' => 'primeiro_contato',
                                                        'processed_params' => { 'body' => { '1' => '[TESTE] Clínica Sorriso' } })
      expect(hot.reload.additional_attributes['qualifier']).to include('first_contact_template' => 'primeiro_contato', 'score' => 90)
      expect(hot.additional_attributes.dig('qualifier', 'first_contact_at')).to be_present
    end

    it 'keeps a name that looks like a variable as text' do
      hot.update!(name: '[TESTE] {{account.name}}')

      first_contact.send!(template, [{ 'contact_id' => hot.id }], sender: user)

      row = CrmOutboundMessage.where(account_id: account.id).sole
      expect(row.content).to include('[TESTE] { {account.name}}')
      expect(row.payload.dig('template_params', 'processed_params', 'body', '1')).to eq('[TESTE] { {account.name}}')
    end

    it 'does not write twice nor to who entered the block list after the proposal' do
      blocked = lead('[TESTE] Bloqueada', score: 80, temperature: 'hot', phone: '+5521966777005')
      first_contact.send!(template, [{ 'contact_id' => hot.id }], sender: user)
      ContactBlacklist.add!(blocked)

      result = first_contact.send!(template, [{ 'contact_id' => hot.id }, { 'contact_id' => blocked.id }, { 'contact_id' => 0 }],
                                   sender: user)

      expect(result).to include('queued' => 0, 'skipped' => { 'contacted' => 1, 'blacklist' => 1, 'invalid' => 1 })
      expect(CrmOutboundMessage.where(account_id: account.id).count).to eq(1)
    end

    it 'stops at the daily limit of the agent' do
      CrmAiTeamAgent.create!(account: account, kind: 'qualifier', enabled: true, daily_limit: 1)
      other = lead('[TESTE] Outra', score: 80, temperature: 'hot', phone: '+5521966777007')

      result = first_contact.send!(template, [{ 'contact_id' => hot.id }, { 'contact_id' => other.id }], sender: user)

      expect(result).to include('queued' => 1, 'skipped' => { 'daily_limit' => 1 })
      expect(first_contact.remaining_today).to eq(0)
      expect(other.reload.additional_attributes['qualifier']).not_to have_key('first_contact_at')
    end

    it 'never goes over 50 a day' do
      CrmAiTeamAgent.create!(account: account, kind: 'qualifier', enabled: true, daily_limit: 500)

      expect(first_contact.daily_limit).to eq(50)
    end

    it 'sends nothing while the sending of the account is paused' do
      allow(CrmSendSetting).to receive(:paused?).with(account.id).and_return(true)

      expect(first_contact.send!(template, [{ 'contact_id' => hot.id }], sender: user))
        .to eq('queued' => 0, 'skipped' => { 'paused' => 1 })
      expect(Conversation.where(account: account).count).to eq(0)
    end
  end
end

require 'rails_helper'

RSpec.describe Crm::AiTeam::Catalog do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }

  def account_user(user)
    user.account_users.find_by(account: account)
  end

  it 'lists every agent and which are available in this version' do
    expect(described_class::AGENTS.keys).to eq(CrmAiTeamAgent::KINDS)
    expect(described_class.available_kinds).to eq(%w[analyst prospector qualifier supervisor organizer trainer builder auditor])
  end

  it 'keeps the Auditor out of the Central and lists who takes custom instructions' do
    expect(described_class.chat?('auditor')).to be(false)
    expect(described_class.chat?('analyst')).to be(true)
    expect(described_class.allowed?(account_user(agent), 'auditor')).to be(false)
    expect(CrmAiTeamAgent::KINDS.select { |kind| described_class.instructions?(kind) }).to eq(%w[analyst qualifier builder auditor])
  end

  it 'marks the Supervisor, the Organizador and the Treinador as suggest-only' do
    %w[supervisor organizer trainer].each do |kind|
      expect(described_class::AGENTS[kind]).to include(available: true, acts: false, suggests: true)
    end
  end

  it 'lets administrators ask every agent' do
    expect(CrmAiTeamAgent::KINDS.map { |kind| described_class.allowed?(account_user(admin), kind) }).to all(be(true))
  end

  it 'follows the role of the person' do
    expect(described_class.allowed?(account_user(agent), 'trainer')).to be(false)
    expect(described_class.allowed?(account_user(agent), 'analyst')).to eq(account_user(agent).allowed?('report_manage'))

    role = create(:custom_role, account: account, permissions: %w[conversation_manage report_manage])
    account_user(agent).update!(custom_role: role)
    expect(described_class.allowed?(account_user(agent).reload, 'analyst')).to be(true)
    expect(described_class.allowed?(account_user(agent), 'prospector')).to be(false)

    role.update!(permissions: %w[conversation_manage])
    expect(described_class.allowed?(account_user(agent).reload, 'analyst')).to be(false)
    expect(described_class.allowed?(nil, 'analyst')).to be(false)
  end

  it 'asks the Organizador for seeing and editing contacts' do
    role = create(:custom_role, account: account, permissions: %w[conversation_manage contact_edit])
    account_user(agent).update!(custom_role: role)
    expect(described_class.allowed?(account_user(agent).reload, 'organizer')).to be(false)

    role.update!(permissions: %w[conversation_manage contact_view contact_edit])
    expect(described_class.allowed?(account_user(agent).reload, 'organizer')).to be(true)
    expect(described_class.permission_label('organizer')).to eq('contact_view,contact_edit')
  end

  it 'asks the Qualificador for seeing and editing contacts, as it lists names and phones of leads' do
    role = create(:custom_role, account: account, permissions: %w[conversation_manage contact_edit])
    account_user(agent).update!(custom_role: role)
    expect(described_class.allowed?(account_user(agent).reload, 'qualifier')).to be(false)

    role.update!(permissions: %w[conversation_manage contact_view contact_edit])
    expect(described_class.allowed?(account_user(agent).reload, 'qualifier')).to be(true)
    expect(described_class.permission_label('qualifier')).to eq('contact_view,contact_edit')
  end

  it 'keeps the Criador de agentes for the Agentes de IA permission, never fully alone' do
    expect(described_class.allowed?(account_user(agent), 'builder')).to be(false)
    expect(described_class.permission_label('builder')).to eq('ai_agent_manage')
    expect(described_class.autonomies('builder')).to eq(%w[suggest limited])
    expect(described_class.autonomies('prospector')).to eq(CrmAiTeamAgent::AUTONOMIES)
  end

  it 'leaves out the agents switched off and the Auditor' do
    CrmAiAuditSetting.for!(account).update!(enabled: true)
    expect(described_class.usable_kinds(account_user(admin))).to eq(%w[analyst prospector qualifier supervisor organizer trainer builder])

    CrmAiTeamAgent.create!(account: account, kind: 'analyst', enabled: false)
    expect(described_class.usable_kinds(account_user(admin))).to eq(%w[prospector qualifier supervisor organizer trainer builder])
  end
end

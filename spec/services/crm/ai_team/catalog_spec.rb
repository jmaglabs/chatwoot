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
    expect(described_class.available_kinds).to eq(CrmAiTeamAgent::KINDS)
    expect(described_class.available_kinds.first(2)).to eq(%w[coordinator analyst])
  end

  it 'keeps the Auditor out of the Central and lists who takes custom instructions' do
    expect(described_class.chat?('auditor')).to be(false)
    expect(described_class.chat?('analyst')).to be(true)
    expect(described_class.allowed?(account_user(agent), 'auditor')).to be(false)
    with_instructions = CrmAiTeamAgent::KINDS.select { |kind| described_class.instructions?(kind) }
    expect(with_instructions).to eq(%w[coordinator analyst qualifier curator builder auditor])
  end

  it 'shows the Auditor and the Treinador inside the card of the Curador (Curador, Auditor e Treinador)' do
    expect(described_class.merged_into('auditor')).to eq('curator')
    expect(described_class.merged_into('trainer')).to eq('curator')
    expect(CrmAiTeamAgent::KINDS.filter_map { |kind| described_class.merged_into(kind) }).to eq(%w[curator curator])
  end

  it 'lets the Treinador answer in the Central as the Curador' do
    expect(described_class.chat?('trainer')).to be(false)
    expect(%w[trainer analyst].map { |kind| described_class.chat_host(kind) }).to eq(%w[curator analyst])
    expect(%w[curator analyst].map { |kind| described_class.chat_parts(kind) }).to eq([%w[trainer], []])
  end

  it 'gives the Treinador no switch of its own' do
    expect(described_class.answers?('trainer')).to be(true)
    expect(described_class.answers?('auditor')).to be(false)
    expect(CrmAiTeamAgent::KINDS.reject { |kind| described_class.own_switch?(kind) }).to eq(%w[trainer])
  end

  it 'marks the Supervisor, the Organizador, the Treinador and the Curador as suggest-only' do
    %w[supervisor organizer trainer curator].each do |kind|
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

  it 'keeps for every system the agents of the Cérebro, and the others for who has the Chat' do
    expect(described_class.shared_kinds).to eq(%w[trainer curator auditor])
    expect(CrmAiTeamAgent::KINDS.select { |kind| described_class.within_reach?(account_user(agent), kind) }).to eq(CrmAiTeamAgent::KINDS)

    role = create(:custom_role, account: account, permissions: %w[conversation_manage report_manage ai_agent_manage])
    account_user(agent).update!(custom_role: role, systems: %w[social])
    expect(CrmAiTeamAgent::KINDS.select { |kind| described_class.within_reach?(account_user(agent), kind) }).to eq(%w[trainer curator auditor])
    expect(%w[analyst builder curator].map { |kind| described_class.allowed?(account_user(agent), kind) }).to eq([false, false, false])

    account_user(agent).update!(systems: %w[chat])
    expect(%w[analyst builder curator].map { |kind| described_class.allowed?(account_user(agent), kind) }).to eq([true, true, false])

    # An administrator has every system.
    account_user(admin).update!(systems: %w[social])
    expect(CrmAiTeamAgent::KINDS.map { |kind| described_class.allowed?(account_user(admin), kind) }).to all(be(true))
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

  it 'leaves out the agents switched off, the Auditor and the Treinador (it answers as the Curador)' do
    CrmAiAuditSetting.for!(account).update!(enabled: true)
    expect(described_class.usable_kinds(account_user(admin))).to eq(%w[analyst prospector qualifier supervisor organizer builder])

    CrmAiTeamAgent.create!(account: account, kind: 'analyst', enabled: false)
    expect(described_class.usable_kinds(account_user(admin))).to eq(%w[prospector qualifier supervisor organizer builder])

    CrmAiSetting.for(account).update!(self_learning_enabled: true)
    expect(described_class.usable_kinds(account_user(admin))).to eq(%w[prospector qualifier supervisor organizer curator builder])
  end

  describe '.rules' do
    it 'sums up the fixed rules of each agent from its flags' do
      expect(CrmAiTeamAgent::KINDS.index_with { |kind| described_class.rules(kind) }).to eq(
        'coordinator' => %w[central_coordinator alone_coordinator uses_ai autonomies never_coordinator who],
        'analyst' => %w[central_analyst reads_only totals_only uses_ai never_sends who],
        'prospector' => %w[central_prospector alone_prospector serper autonomies never_sends who],
        'qualifier' => %w[central_qualifier alone_qualifier uses_ai autonomies first_contact who],
        'supervisor' => %w[central_supervisor suggests_only no_ai never_sends who],
        'organizer' => %w[central_organizer suggests_only no_ai never_sends who],
        'trainer' => %w[central_trainer suggests_only hides_data no_ai never_sends who],
        'curator' => %w[central_curator learns_by_choice curator_reads curator_audits auditor_learns curator_trains hides_data uses_ai_budget
                        never_sends who],
        'builder' => %w[central_builder alone_builder uses_ai autonomies never_builder who],
        'auditor' => %w[daily_audit rates_only auditor_learns uses_ai never_sends admins_only]
      )
    end

    it 'follows the flags: autonomy only for the ones that act, the AI only with instructions' do
      CrmAiTeamAgent::KINDS.each do |kind|
        rules = described_class.rules(kind)
        expect(rules.size).to be_between(3, 10)
        expect(rules.include?('autonomies')).to eq(described_class.info(kind)[:acts])
        expect(rules.intersect?(%w[uses_ai uses_ai_budget])).to eq(described_class.instructions?(kind))
        expect(rules.include?('who')).to eq(described_class.answers?(kind))
      end
    end

    it 'has a text for every rule on the screens, in pt-BR and in English' do
      %w[pt_BR en].each do |locale|
        texts = JSON.parse(Rails.root.join("app/javascript/dashboard/i18n/locale/#{locale}/crmAiTeam.json").read)
        keys = texts.dig('CRM_AI_TEAM', 'RULES').keys
        CrmAiTeamAgent::KINDS.flat_map { |kind| described_class.rules(kind) }.uniq.each do |rule|
          expect(keys).to include(rule.upcase), "#{locale} has no CRM_AI_TEAM.RULES.#{rule.upcase}"
        end
      end
    end
  end
end

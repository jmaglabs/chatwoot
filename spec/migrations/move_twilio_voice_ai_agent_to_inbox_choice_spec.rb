# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('db/migrate/20270217100000_move_twilio_voice_ai_agent_to_inbox_choice')

RSpec.describe MoveTwilioVoiceAiAgentToInboxChoice do
  subject(:migration) { described_class.new }

  include_context 'with Twilio voice encryption'

  let(:account) { create(:account) }
  let(:sofia) { create(:crm_ai_agent, account: account, name: 'Sofia') }
  let(:bruno) { create(:crm_ai_agent, account: account, name: 'Bruno') }

  def voice_inbox(settings, agents: [], router: nil)
    channel = create(:channel_twilio_voice, account: account)
    channel.update_columns(ai_voice_settings: { 'voice' => 'cedar', 'greeting' => 'Olá!' }.merge(settings)) # rubocop:disable Rails/SkipsModelValidations
    agents.each { |agent| CrmAiAgentInbox.create!(crm_ai_agent: agent, inbox: channel.inbox) }
    CrmAiRouterInbox.create!(crm_ai_router: router, inbox: channel.inbox) if router
    channel
  end

  def run_up
    ActiveRecord::Migration.suppress_messages { migration.up }
  end

  def answered_by(channel)
    [CrmAiAgentInbox.where(inbox_id: channel.inbox.id).pluck(:crm_ai_agent_id),
     CrmAiRouterInbox.where(inbox_id: channel.inbox.id).pluck(:crm_ai_router_id)]
  end

  it 'moves the agent chosen in "Ligações" to "Quem atende", in place of another agent or router' do
    alone = voice_inbox({ 'enabled' => true, 'agent_id' => sofia.id })
    replaced = voice_inbox({ 'enabled' => true, 'agent_id' => sofia.id }, agents: [bruno])
    routed = voice_inbox({ 'enabled' => true, 'agent_id' => sofia.id }, router: create(:crm_ai_router, account: account))

    run_up

    [alone, replaced, routed].each do |channel|
      expect(answered_by(channel)).to eq([[sofia.id], []])
      expect(channel.reload).to be_ai_voice_on
      expect(TwilioVoice::Ai::Setup.new(channel: channel).agent).to eq(sofia)
    end
  end

  it 'keeps "Quem atende" when the AI was on without an agent of its own' do
    channel = voice_inbox({ 'enabled' => true, 'agent_id' => nil }, agents: [bruno])

    run_up

    expect(answered_by(channel)).to eq([[bruno.id], []])
    expect(channel.reload).to be_ai_voice_on
  end

  it 'leaves "Quem atende" on "Nenhum" when the AI was off, so the calls still ring the team' do
    off_with_link = voice_inbox({ 'enabled' => false, 'agent_id' => sofia.id }, agents: [bruno])
    off_alone = voice_inbox({ 'enabled' => false, 'agent_id' => sofia.id })
    never_saved = voice_inbox({})

    run_up

    [off_with_link, off_alone, never_saved].each do |channel|
      expect(answered_by(channel)).to eq([[], []])
      expect(channel.reload).not_to be_ai_voice_on
    end
  end

  it 'ignores an agent of another account' do
    channel = voice_inbox({ 'enabled' => true, 'agent_id' => create(:crm_ai_agent).id }, agents: [bruno])

    run_up

    expect(answered_by(channel)).to eq([[bruno.id], []])
  end

  it 'drops the old switch and agent and keeps the voice, the greeting and the limits' do
    channel = voice_inbox({ 'enabled' => true, 'agent_id' => sofia.id, 'max_seconds' => 120 })

    run_up

    expect(channel.reload.ai_voice_settings).to eq('voice' => 'cedar', 'greeting' => 'Olá!', 'max_seconds' => 120)
  end

  it 'does not touch the links of other inboxes' do
    other_inbox = create(:inbox, account: account)
    CrmAiAgentInbox.create!(crm_ai_agent: bruno, inbox: other_inbox)
    voice_inbox({ 'enabled' => false })

    run_up

    expect(CrmAiAgentInbox.where(inbox_id: other_inbox.id).pluck(:crm_ai_agent_id)).to eq([bruno.id])
  end

  it 'brings the switch and the agent back from "Quem atende" when it is undone' do
    on = voice_inbox({ 'enabled' => true, 'agent_id' => sofia.id })
    off = voice_inbox({ 'enabled' => false })
    run_up

    ActiveRecord::Migration.suppress_messages { migration.down }

    expect(on.reload.ai_voice_settings).to include('enabled' => true, 'agent_id' => sofia.id, 'voice' => 'cedar')
    expect(off.reload.ai_voice_settings).to include('enabled' => false, 'agent_id' => nil)
  end
end

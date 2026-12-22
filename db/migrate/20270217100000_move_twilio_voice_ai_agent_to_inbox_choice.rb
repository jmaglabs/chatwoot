# Whether the AI answers the calls of a "Ligação (Twilio)" inbox, and which agent, now lives only in "Quem atende"
# (crm_ai_agent_inboxes / crm_ai_router_inboxes, Channel::TwilioVoice#ai_voice_on?). Until now the "Ligações" tab had
# its own switch and agent in channel_twilio_voice.ai_voice_settings ("enabled", "agent_id"), and the two could disagree.
# Every inbox keeps doing what it did:
#   - switch on with an agent chosen: that agent is the one in "Quem atende" (it takes the place of another agent or
#     router there, which did not answer the calls);
#   - switch on without an agent: "Quem atende" already had who answered, nothing changes;
#   - switch off: the calls rang the team, so "Quem atende" goes to "Nenhum" (the links there did not answer calls).
# Then "enabled" and "agent_id" leave ai_voice_settings. Undone, they come back from "Quem atende".
# rubocop:disable Style/OneClassPerFile
class MoveTwilioVoiceAiAgentToInboxChoice < ActiveRecord::Migration[7.1]
  class Channel < ActiveRecord::Base
    self.table_name = 'channel_twilio_voice'
  end

  class Inbox < ActiveRecord::Base
    self.table_name = 'inboxes'
  end

  class AgentLink < ActiveRecord::Base
    self.table_name = 'crm_ai_agent_inboxes'
  end

  class RouterLink < ActiveRecord::Base
    self.table_name = 'crm_ai_router_inboxes'
  end

  class Agent < ActiveRecord::Base
    self.table_name = 'crm_ai_agents'
  end

  OLD_KEYS = %w[enabled agent_id].freeze

  def up
    each_inbox do |channel, inbox|
      settings = channel.ai_voice_settings.to_h
      on = ActiveModel::Type::Boolean.new.cast(settings['enabled']) == true
      agent_id = settings['agent_id'].presence&.to_i

      if on && agent_id && Agent.exists?(id: agent_id, account_id: channel.account_id)
        choose_agent(inbox.id, agent_id)
      elsif !on
        nobody_answers(inbox.id)
      end
      channel.update_columns(ai_voice_settings: settings.except(*OLD_KEYS)) # rubocop:disable Rails/SkipsModelValidations
    end
  end

  def down
    each_inbox do |channel, inbox|
      agent_id = AgentLink.where(inbox_id: inbox.id).minimum(:crm_ai_agent_id)
      on = agent_id.present? || RouterLink.exists?(inbox_id: inbox.id)
      settings = channel.ai_voice_settings.to_h.merge('enabled' => on, 'agent_id' => agent_id)
      channel.update_columns(ai_voice_settings: settings) # rubocop:disable Rails/SkipsModelValidations
    end
  end

  private

  def each_inbox
    Channel.find_each do |channel|
      inbox = Inbox.find_by(channel_type: 'Channel::TwilioVoice', channel_id: channel.id)
      next if inbox.nil?

      yield channel, inbox
    end
  end

  def choose_agent(inbox_id, agent_id)
    RouterLink.where(inbox_id: inbox_id).delete_all
    AgentLink.where(inbox_id: inbox_id).where.not(crm_ai_agent_id: agent_id).delete_all
    AgentLink.create!(inbox_id: inbox_id, crm_ai_agent_id: agent_id) unless AgentLink.exists?(inbox_id: inbox_id)
    say "inbox #{inbox_id}: AI agent #{agent_id} answers the calls (Quem atende)"
  end

  def nobody_answers(inbox_id)
    removed = AgentLink.where(inbox_id: inbox_id).delete_all + RouterLink.where(inbox_id: inbox_id).delete_all
    say "inbox #{inbox_id}: AI was off for calls, Quem atende is Nenhum (#{removed} link(s) removed)" if removed.positive?
  end
end
# rubocop:enable Style/OneClassPerFile

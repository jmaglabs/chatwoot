# OpenAI left the voice services of the Respostas em áudio (its voices shut down
# on 06/01/2027). The agents that read their answers with OpenAI, published or
# in a draft, move to ElevenLabs when the account has a key turned on there
# (with no voice yet: they answer in text, and Execuções says "nenhuma voz
# escolhida", until someone chooses one), else the audio replies are turned off.
# Old versions keep what they had: restoring one turns the audio off
# (CrmAiAgentVoice). Nothing is deleted.
class MoveVoiceRepliesOffOpenai < ActiveRecord::Migration[7.1]
  ELEVENLABS = <<~SQL.squish.freeze
    EXISTS (SELECT 1 FROM crm_ai_voice_keys k WHERE k.account_id = crm_ai_agents.account_id AND k.provider = 'elevenlabs' AND k.enabled)
  SQL

  def up
    execute <<~SQL.squish
      UPDATE crm_ai_agents SET voice_provider = 'elevenlabs', voice_id = NULL WHERE voice_provider = 'openai' AND #{ELEVENLABS}
    SQL
    execute <<~SQL.squish
      UPDATE crm_ai_agents SET voice_reply = 'off', voice_provider = NULL, voice_id = NULL, voice_speed = NULL WHERE voice_provider = 'openai'
    SQL
    execute <<~SQL.squish
      UPDATE crm_ai_agents SET draft = draft || '{"voice_provider": "elevenlabs", "voice_id": null}'::jsonb
      WHERE draft ->> 'voice_provider' = 'openai' AND #{ELEVENLABS}
    SQL
    execute <<~SQL.squish
      UPDATE crm_ai_agents SET draft = draft || '{"voice_reply": "off", "voice_provider": null, "voice_id": null, "voice_speed": null}'::jsonb
      WHERE draft ->> 'voice_provider' = 'openai'
    SQL
  end

  def down
    # Nothing to undo: OpenAI is no longer a voice service.
  end
end

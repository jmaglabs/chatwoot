# The Equipe de IA and AI without an agent now always use the main AI of the account
# (crm_ai_settings.ai_chain), no longer a choice of their own (agentless_provider and
# agentless_model). An account that had chosen one and has no main AI would stop: that
# choice becomes its main AI. A list the account already has is never touched, and
# neither is an account whose choice had no key (it was already stopped).
#
# The two columns stay, with what they had, so the previous image works after a rollback.
# Down has nothing to undo: that image reads the list the same way.
class FillMainAiFromAgentlessChoice < ActiveRecord::Migration[7.1]
  def up
    fill_main_ai
  end

  def down; end

  # With several keys of the provider and no list, the first one saved was the one in use.
  def fill_main_ai
    execute(<<~SQL.squish)
      UPDATE crm_ai_settings s
      SET ai_chain = jsonb_build_array(jsonb_build_object('provider', k.provider, 'key_id', k.key_id, 'model', s.agentless_model))
      FROM (SELECT account_id, provider, MIN(id) AS key_id FROM crm_ai_provider_keys GROUP BY account_id, provider
            UNION ALL
            SELECT account_id, provider, MIN(id) FROM crm_ai_voice_keys WHERE provider = 'openrouter' AND enabled
            GROUP BY account_id, provider) k
      WHERE k.account_id = s.account_id AND k.provider = s.agentless_provider
        AND s.ai_chain = '[]'::jsonb AND COALESCE(s.agentless_model, '') <> ''
    SQL
  end
end

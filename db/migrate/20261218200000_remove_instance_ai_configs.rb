# AI settings live only in each account now (Configurações › Inteligência
# artificial). This deletes the old AI values the Super Admin kept for the whole
# instance, keys included.
#
# It first runs the same copy as 20261218000100 (it never overwrites a key the
# account saved), so nothing is lost. When the copy is skipped (no account 1, or
# encryption is not configured), the values stay and nothing is deleted.
# Never prints a key: only a short status.
class RemoveInstanceAiConfigs < ActiveRecord::Migration[7.1]
  NAMES = %w[
    CRM_TRIAGE_PROVIDER
    CRM_TRIAGE_ANTHROPIC_API_KEY
    CRM_TRIAGE_ANTHROPIC_MODEL
    CRM_TRIAGE_GEMINI_API_KEY
    CRM_TRIAGE_GEMINI_MODEL
    CRM_AI_PRICING
    CAPTAIN_OPEN_AI_API_KEY
    CAPTAIN_OPEN_AI_MODEL
    CAPTAIN_OPEN_AI_ENDPOINT
    CAPTAIN_OPENROUTER_API_KEY
    CAPTAIN_OPENROUTER_DECISION_MODEL_ENDPOINT
  ].freeze

  def up
    status = Crm::Ai::InstanceKeysCopy.new.perform
    if status.start_with?('skipped')
      say "AI instance values kept (#{status})"
      return
    end

    removed = InstallationConfig.where(name: NAMES).delete_all
    clear_cache
    say "AI instance values removed: #{removed}"
  end

  def down; end

  private

  def clear_cache
    GlobalConfig.invalidate_cache(*NAMES)
  rescue StandardError => e
    say "AI instance values: cache not cleared (#{e.class})"
  end
end

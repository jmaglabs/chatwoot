module AccountSettingsSchema
  extend ActiveSupport::Concern

  CAPTAIN_MODEL_PROPERTIES = Llm::Models.model_feature_keys.index_with { { 'type': %w[string null] } }.freeze
  CAPTAIN_FEATURE_PROPERTIES = Llm::Models.feature_keys.index_with { { 'type': %w[boolean null] } }.freeze

  SETTINGS_PARAMS_SCHEMA = {
    'type': 'object',
    'properties':
      {
        'auto_resolve_after': { 'type': %w[integer null], 'maximum': 1_439_856 },
        'auto_resolve_message': { 'type': %w[string null] },
        'auto_resolve_ignore_waiting': { 'type': %w[boolean null] },
        'audio_transcriptions': { 'type': %w[boolean null] },
        'auto_translate': { 'type': %w[boolean null] },
        'translation_provider': { 'type': %w[string null], 'enum': ['captain', 'google_translate', nil] },
        'auto_resolve_label': { 'type': %w[string null] },
        'enforce_mfa': { 'type': %w[boolean null] },
        'keep_pending_on_bot_failure': { 'type': %w[boolean null] },
        # Robôs externos (MCP e webhook de robô) podem ler notas privadas. nil = sim.
        'bots_read_private_notes': { 'type': %w[boolean null] },
        'copilot_classic_layout': { 'type': %w[boolean null] },
        # Reminders of a stalled support case (Crm::SupportCases.reminder_settings). nil = on, 24 hours, 3 times.
        'case_reminder_enabled': { 'type': %w[boolean null] },
        'case_reminder_interval_hours': { 'type': %w[integer null], 'minimum': 1, 'maximum': 168 },
        'case_reminder_max': { 'type': %w[integer null], 'minimum': 1, 'maximum': 10 },
        # Automatic temperature of the leads (Crm::Leads::Temperature). nil = on, 3 and 7 days.
        'lead_temperature_auto': { 'type': %w[boolean null] },
        'lead_temperature_hot_days': { 'type': %w[integer null], 'minimum': 1, 'maximum': 90 },
        'lead_temperature_warm_days': { 'type': %w[integer null], 'minimum': 1, 'maximum': 180 },
        # Who answers the customer (Conversations::ReplyRule). nil = only the assignees; takeover after idle minutes off.
        'reply_only_assignee': { 'type': %w[boolean null] },
        'assignee_idle_minutes': { 'type': %w[integer null], 'enum': [15, 30, 60, 120, nil] },
        # New conversations wait, pending, for a person to take them (Conversations::PendingRule). nil = off.
        'new_conversations_pending': { 'type': %w[boolean null] },
        # Automatic retention (LGPD, Lgpd::Retention). nil = off, 24 months.
        'lgpd_retention_enabled': { 'type': %w[boolean null] },
        'lgpd_retention_months': { 'type': %w[integer null], 'minimum': 6, 'maximum': 120 },
        # Texts and payment methods of "Solicitar pagamento" (PaymentRequests::Settings). nil = default texts, all methods.
        'payment_request': PaymentRequests::Settings::SCHEMA,
        'captain_auto_resolve_mode': { 'type': %w[string null], 'enum': ['evaluated', 'legacy', 'disabled', nil] },
        'conversation_required_attributes': {
          'type': %w[array null],
          'items': { 'type': 'string' }
        },
        'captain_models': {
          'type': %w[object null],
          'properties': CAPTAIN_MODEL_PROPERTIES,
          'additionalProperties': false
        },
        'captain_features': {
          'type': %w[object null],
          'properties': CAPTAIN_FEATURE_PROPERTIES,
          'additionalProperties': false
        },
        'copilot': {
          'type': %w[object null],
          'properties': {
            'show_on_home': { 'type': %w[boolean null] },
            'assistant_id': { 'type': %w[integer null] }
          },
          'additionalProperties': false
        }
      },
    'required': [],
    'additionalProperties': true
  }.to_json.freeze
end

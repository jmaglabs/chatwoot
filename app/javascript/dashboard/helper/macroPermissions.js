// What the actions of a macro ask from the role of who runs it
// (Macro::ACTION_PERMISSIONS on the server).
const ACTION_PERMISSIONS = {
  send_message: 'conversation_reply',
  send_attachment: 'conversation_reply',
  assign_team: 'conversation_assign',
  assign_agent: 'conversation_assign',
  remove_assigned_agent: 'conversation_assign',
  remove_assigned_team: 'conversation_assign',
  add_label: 'conversation_update',
  remove_label: 'conversation_update',
  mute_conversation: 'conversation_update',
  change_status: 'conversation_update',
  resolve_conversation: 'conversation_update',
  snooze_conversation: 'conversation_update',
  change_priority: 'conversation_update',
  send_email_transcript: 'conversation_export',
};

export const canRunMacro = (macro, can) =>
  (macro.actions || []).every(
    ({ action_name: name }) =>
      !ACTION_PERMISSIONS[name] || can(ACTION_PERMISSIONS[name])
  );

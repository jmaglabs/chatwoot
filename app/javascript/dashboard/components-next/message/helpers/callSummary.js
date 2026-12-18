// The sentence of a call is written by the server in the language of the account
// (config/locales/{whatsapp_voice_calls,twilio_voice_calls,conversation_video_calls}),
// and it also goes to the conversation list, the exports and the notifications, where
// it has to make sense on its own. The card already says "Ligação #12", so it shows the
// same sentence without that word. Only the start changes: names come after it.
const SHORTER = [
  // pt_BR
  [/^Número ocupado ou ligação recusada/, 'Ocupado ou recusada'],
  [/^Cliente recusou a ligação/, 'Cliente recusou'],
  [/^Chamada de vídeo /, 'Vídeo · '],
  [/^Ligação do WhatsApp:? /, ''],
  [/^Ligação:? /, ''],
  // en
  [/^Number busy or call rejected/, 'Busy or rejected'],
  [/^Video call /, 'Video · '],
  [/^(Incoming|Outgoing|Missed) call/, '$1'],
  [/^WhatsApp call:? /, ''],
  [/^Call:? /, ''],
];

/**
 * "Ligação recebida · 0:09 · atendida por Ana" => "Recebida · 0:09 · atendida por Ana".
 * A sentence it does not know stays whole.
 */
export const callSummary = (sentence = '') => {
  const rule = SHORTER.find(([start]) => start.test(sentence));
  if (!rule) return sentence;
  const summary = sentence.replace(...rule);
  return summary.charAt(0).toUpperCase() + summary.slice(1);
};

const SOURCES = {
  whatsapp: 'whatsappVoiceCall',
  twilio: 'twilioVoiceCall',
  video: 'conversationVideoCall',
};

// Phone calls say if there is a recording; WhatsApp calls say how it is going.
const recordingOf = ({ recording, hasRecording, status }) =>
  recording || (hasRecording && status === 'completed' ? 'ready' : '');

/**
 * The call an activity message is about, whatever the channel, or null.
 * `number` is missing in a line written before calls had a number.
 */
export const callOfMessage = contentAttributes => {
  const source = Object.keys(SOURCES).find(
    key => contentAttributes?.[SOURCES[key]]?.id
  );
  if (!source) return null;

  const call = contentAttributes[SOURCES[source]];
  return {
    id: call.id,
    source,
    number: call.displayId || null,
    direction: call.direction || '',
    recording: recordingOf(call),
    transcript: call.transcript || '',
    parts: call.recordingParts || 1,
  };
};

/**
 * One card per call. An old video call has a line for the start and another for the end:
 * only the last one stays, and it says who ended it and how long it took.
 */
export const oneLinePerCall = messages => {
  const keyOf = ({ contentAttributes }) => {
    const call = callOfMessage(contentAttributes);
    return call && `${call.source}-${call.id}`;
  };
  const lastLines = new Map(messages.map(one => [keyOf(one), one]));
  return messages.filter(one => {
    const key = keyOf(one);
    return !key || lastLines.get(key) === one;
  });
};

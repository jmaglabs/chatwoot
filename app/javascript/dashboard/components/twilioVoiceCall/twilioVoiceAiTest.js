// "Testar no navegador" of the AI of a "Ligação (Twilio)" inbox: the browser talks to OpenAI Realtime by
// WebRTC with a short-lived secret from Chatwoot (TwilioVoice::Ai::BrowserTest), with the same instructions,
// tools, opening message and goodbyes as a phone call (TwilioVoice::Ai::Session). The usage of each response
// and transcription goes back to Chatwoot at the end, which prices it in "Uso da IA".
export const REALTIME_CALLS_URL = 'https://api.openai.com/v1/realtime/calls';
export const EVENTS_CHANNEL = 'oai-events';
const HANDOFF_TOOL = 'transfer_to_human';
const END_TOOL = 'end_call';

export const createTestState = session => ({
  farewells: session?.farewells || {},
  transcript: [],
  responses: [],
  transcriptions: [],
  outcome: null,
  summary: '',
  toolPending: false,
  farewellAsked: false,
  done: false,
});

const parseArguments = json => {
  try {
    const value = JSON.parse(json || '{}');
    return value && typeof value === 'object' ? value : {};
  } catch (error) {
    return {};
  }
};

const toolCalled = (state, event) => {
  const args = parseArguments(event.arguments);
  let output = { status: 'error', error: 'unknown tool' };
  if (event.name === HANDOFF_TOOL || event.name === END_TOOL) {
    state.outcome = event.name === HANDOFF_TOOL ? 'handoff' : 'ended';
    state.summary = String(args.summary || '');
    state.toolPending = true;
    output = {
      status: state.outcome === 'handoff' ? 'transferring' : 'ending',
    };
  }
  return [
    {
      type: 'conversation.item.create',
      item: {
        type: 'function_call_output',
        call_id: event.call_id,
        output: JSON.stringify(output),
      },
    },
  ];
};

// The goodbye after a tool, once the response that called it is done (like the phone call).
const responseDone = (state, event) => {
  if (event.response?.usage) state.responses.push(event.response.usage);
  if (state.farewellAsked) {
    state.done = true;
    return [];
  }
  if (!state.toolPending) return [];

  state.farewellAsked = true;
  const text = state.farewells[state.outcome] || state.farewells.ended || '';
  return [
    {
      type: 'conversation.item.create',
      item: {
        type: 'message',
        role: 'system',
        content: [{ type: 'input_text', text }],
      },
    },
    { type: 'response.create', response: {} },
  ];
};

// Updates the state with one OpenAI event and returns the events to send back.
export const applyRealtimeEvent = (state, event) => {
  switch (event?.type) {
    case 'conversation.item.input_audio_transcription.completed':
      if (event.transcript) {
        state.transcript.push({ speaker: 'caller', text: event.transcript });
      }
      if (event.usage) state.transcriptions.push(event.usage);
      return [];
    case 'response.output_audio_transcript.done':
      if (event.transcript) {
        state.transcript.push({ speaker: 'ai', text: event.transcript });
      }
      return [];
    case 'response.function_call_arguments.done':
      return toolCalled(state, event);
    case 'response.done':
      return responseDone(state, event);
    default:
      return [];
  }
};

export const usageReport = state => ({
  responses: state.responses,
  transcriptions: state.transcriptions,
});

// Opens the WebRTC session: microphone out, AI audio in, events on the data channel.
export const connectRealtime = async ({
  clientSecret,
  stream,
  audioElement,
  onEvent,
  onOpen,
  RTC = window.RTCPeerConnection,
  fetchImpl = window.fetch.bind(window),
}) => {
  const peer = new RTC();
  peer.ontrack = ({ streams }) => {
    if (audioElement) audioElement.srcObject = streams[0];
  };
  stream.getTracks().forEach(track => peer.addTrack(track, stream));
  const channel = peer.createDataChannel(EVENTS_CHANNEL);
  const send = event => {
    if (channel.readyState === 'open') channel.send(JSON.stringify(event));
  };
  channel.onopen = () => onOpen?.(send);
  channel.onmessage = ({ data }) => {
    try {
      onEvent(JSON.parse(data), send);
    } catch (error) {
      // An event that is not JSON is ignored.
    }
  };

  const offer = await peer.createOffer();
  await peer.setLocalDescription(offer);
  const response = await fetchImpl(REALTIME_CALLS_URL, {
    method: 'POST',
    body: offer.sdp,
    headers: {
      Authorization: `Bearer ${clientSecret}`,
      'Content-Type': 'application/sdp',
    },
  });
  if (!response.ok) {
    peer.close();
    throw new Error(`realtime_${response.status}`);
  }
  await peer.setRemoteDescription({
    type: 'answer',
    sdp: await response.text(),
  });

  return {
    send,
    close: () => {
      channel.close();
      peer.close();
      stream.getTracks().forEach(track => track.stop());
    },
  };
};

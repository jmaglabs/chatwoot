import {
  REALTIME_CALLS_URL,
  applyRealtimeEvent,
  connectRealtime,
  createTestState,
  usageReport,
} from './twilioVoiceAiTest';

const farewells = { handoff: 'Diga que vai transferir.', ended: 'Diga tchau.' };

describe('twilioVoiceAiTest', () => {
  it('keeps the transcript of both sides and the usage to report', () => {
    const state = createTestState({ farewells });

    applyRealtimeEvent(state, {
      type: 'response.output_audio_transcript.done',
      transcript: 'Olá!',
    });
    applyRealtimeEvent(state, {
      type: 'conversation.item.input_audio_transcription.completed',
      transcript: 'Que horas abre?',
      usage: { type: 'duration', seconds: 3 },
    });
    applyRealtimeEvent(state, {
      type: 'response.done',
      response: { usage: { input_tokens: 10, output_tokens: 5 } },
    });

    expect(state.transcript).toEqual([
      { speaker: 'ai', text: 'Olá!' },
      { speaker: 'caller', text: 'Que horas abre?' },
    ]);
    expect(usageReport(state)).toEqual({
      responses: [{ input_tokens: 10, output_tokens: 5 }],
      transcriptions: [{ type: 'duration', seconds: 3 }],
    });
  });

  it('answers a transfer, asks the goodbye after the response and then is done', () => {
    const state = createTestState({ farewells });

    const sent = applyRealtimeEvent(state, {
      type: 'response.function_call_arguments.done',
      call_id: 'c1',
      name: 'transfer_to_human',
      arguments: JSON.stringify({
        reason: 'customer_asked',
        summary: 'Pedido 12',
      }),
    });
    expect(sent).toEqual([
      {
        type: 'conversation.item.create',
        item: {
          type: 'function_call_output',
          call_id: 'c1',
          output: JSON.stringify({ status: 'transferring' }),
        },
      },
    ]);
    expect([state.outcome, state.summary]).toEqual(['handoff', 'Pedido 12']);

    const goodbye = applyRealtimeEvent(state, {
      type: 'response.done',
      response: {},
    });
    expect(goodbye.map(event => event.type)).toEqual([
      'conversation.item.create',
      'response.create',
    ]);
    expect(goodbye[0].item.content[0].text).toBe('Diga que vai transferir.');
    expect(state.done).toBe(false);

    applyRealtimeEvent(state, { type: 'response.done', response: {} });
    expect(state.done).toBe(true);
  });

  it('refuses an unknown tool and ignores bad arguments', () => {
    const state = createTestState({ farewells });

    const sent = applyRealtimeEvent(state, {
      type: 'response.function_call_arguments.done',
      call_id: 'c2',
      name: 'other',
      arguments: '{oops',
    });

    expect(JSON.parse(sent[0].item.output).status).toBe('error');
    expect(state.outcome).toBeNull();
  });

  it('sends the SDP offer to OpenAI with the short-lived secret only', async () => {
    const channel = { readyState: 'open', send: vi.fn(), close: vi.fn() };
    const peer = {
      addTrack: vi.fn(),
      createDataChannel: vi.fn(() => channel),
      createOffer: vi.fn(async () => ({ type: 'offer', sdp: 'v=0 offer' })),
      setLocalDescription: vi.fn(),
      setRemoteDescription: vi.fn(),
      close: vi.fn(),
    };
    const RTC = vi.fn(() => peer);
    const track = { stop: vi.fn() };
    const stream = { getTracks: () => [track] };
    const fetchImpl = vi.fn(async () => ({
      ok: true,
      text: async () => 'v=0 answer',
    }));
    const onEvent = vi.fn();

    const connection = await connectRealtime({
      clientSecret: 'ek_fixture',
      stream,
      onEvent,
      RTC,
      fetchImpl,
    });

    expect(peer.createDataChannel).toHaveBeenCalledWith('oai-events');
    expect(fetchImpl).toHaveBeenCalledWith(REALTIME_CALLS_URL, {
      method: 'POST',
      body: 'v=0 offer',
      headers: {
        Authorization: 'Bearer ek_fixture',
        'Content-Type': 'application/sdp',
      },
    });
    expect(peer.setRemoteDescription).toHaveBeenCalledWith({
      type: 'answer',
      sdp: 'v=0 answer',
    });

    channel.onmessage({ data: JSON.stringify({ type: 'response.done' }) });
    expect(onEvent).toHaveBeenCalledWith(
      { type: 'response.done' },
      connection.send
    );

    connection.close();
    expect(track.stop).toHaveBeenCalled();
    expect(peer.close).toHaveBeenCalled();
  });

  it('fails when OpenAI refuses the offer', async () => {
    const peer = {
      addTrack: vi.fn(),
      createDataChannel: vi.fn(() => ({})),
      createOffer: vi.fn(async () => ({ sdp: 'x' })),
      setLocalDescription: vi.fn(),
      close: vi.fn(),
    };

    await expect(
      connectRealtime({
        clientSecret: 'ek',
        stream: { getTracks: () => [] },
        onEvent: vi.fn(),
        RTC: vi.fn(() => peer),
        fetchImpl: vi.fn(async () => ({ ok: false, status: 401 })),
      })
    ).rejects.toThrow('realtime_401');
    expect(peer.close).toHaveBeenCalled();
  });
});

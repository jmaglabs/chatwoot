import { buildCallSteps } from '../whatsappCallSteps';

const build = (overrides = {}) =>
  buildCallSteps({
    metaStatus: 'ENABLED',
    receiveOn: true,
    outboundOn: false,
    resourceOn: true,
    embeddedSignup: false,
    hasCallsEvent: false,
    ...overrides,
  });
const states = result =>
  ['NUMBER', 'RECEIVE', 'EVENTS', 'OUTBOUND'].map(key => {
    const { state, blockedBy } = result.steps[key];
    return blockedBy ? `${state}:${blockedBy}` : state;
  });

describe('buildCallSteps', () => {
  it.each([
    // metaStatus, receiveOn, outboundOn, states, current, ready
    ['DISABLED', false, false, 'now blocked:1 later blocked:1', 'NUMBER', 0],
    ['UNKNOWN', false, false, 'now blocked:1 later blocked:1', 'NUMBER', 0],
    ['ERROR', false, false, 'problem blocked:1 later blocked:1', 'NUMBER', 0],
    ['ENABLED', false, false, 'done now later blocked:2', 'RECEIVE', 1],
    ['ENABLED', true, false, 'done done now optional', 'EVENTS', 2],
    ['ENABLED', true, true, 'done done now done', 'EVENTS', 2],
    ['DISABLED', true, false, 'now problem later blocked:1', 'NUMBER', 0],
    ['DISABLED', true, true, 'now problem later problem', 'NUMBER', 0],
    // Meta did not answer: what is on stays as it is, nothing new is unlocked.
    ['ERROR', true, true, 'problem done later done', 'NUMBER', 1],
    ['ERROR', true, false, 'problem done later blocked:1', 'NUMBER', 1],
  ])(
    'Meta %s, receive %s, make %s',
    (metaStatus, receiveOn, outboundOn, expected, current, ready) => {
      const result = build({ metaStatus, receiveOn, outboundOn });
      expect(states(result).join(' ')).toBe(expected);
      expect(result.current).toBe(current);
      expect(result.ready).toBe(ready);
      expect(result.isWorking).toBe(false);
    }
  );

  it.each([
    [false, false, 'problem blocked:1 blocked:1 blocked:1'],
    [true, false, 'problem problem blocked:1 blocked:1'],
    [true, true, 'problem problem blocked:1 problem'],
  ])(
    'tied to another calling system (SIP), receive %s, make %s',
    (receiveOn, outboundOn, expected) => {
      const result = build({
        sipOn: true,
        receiveOn,
        outboundOn,
        hasCallsEvent: true,
      });
      expect(states(result).join(' ')).toBe(expected);
      expect(result).toMatchObject({
        current: 'NUMBER',
        ready: 0,
        isWorking: false,
      });
    }
  );

  it('works once a call event arrived, with or without making calls', () => {
    expect(build({ hasCallsEvent: true })).toMatchObject({
      current: null,
      ready: 3,
      total: 3,
      isWorking: true,
    });
    expect(
      states(build({ hasCallsEvent: true, outboundOn: true })).join(' ')
    ).toBe('done done done done');
  });

  it('treats the events step of an embedded signup inbox as ready once it receives calls', () => {
    expect(build({ embeddedSignup: true }).isWorking).toBe(true);
    expect(
      build({ embeddedSignup: true, receiveOn: false }).steps.EVENTS.state
    ).toBe('later');
  });

  it('never locks another step because of the events step', () => {
    expect(build().steps.OUTBOUND.state).toBe('optional');
  });

  it('locks making calls while the account resource is off, even if the inbox had it on', () => {
    const result = build({
      resourceOn: false,
      outboundOn: true,
      hasCallsEvent: true,
    });
    expect(result.steps.OUTBOUND).toEqual({
      state: 'blocked',
      blockedBy: 'resource',
    });
    expect(result.isWorking).toBe(true);
  });
});

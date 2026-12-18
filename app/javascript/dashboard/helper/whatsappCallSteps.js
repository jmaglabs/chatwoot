// Steps of the calls tab of a WhatsApp Cloud API inbox
// (settingsPage/WhatsappVoiceCallsPage.vue). Each step depends on the ones
// before it, except EVENTS: Chatwoot cannot see whether the "calls" field is
// subscribed at Meta, so that step warns but never locks another one.
//
// States: done, now (do it now), later (its turn has not come, not locked),
// blocked (blockedBy = number of the step to finish, or 'resource'),
// optional, problem.
//
// While the number is tied to another calling system (SIP), calls do not reach
// Chatwoot even with Calling on at Meta: the number step has a problem and
// nothing after it is ready.
export const CALL_STEPS = [
  'NUMBER',
  'RECEIVE',
  'EVENTS',
  'OUTBOUND',
  'CAPTURE',
];
const REQUIRED_STEPS = ['NUMBER', 'RECEIVE', 'EVENTS'];
const SIP = 'SIP';
// Meta answered that calls cannot reach Chatwoot (no answer does not count).
const isNumberOff = metaStatus => ['DISABLED', SIP].includes(metaStatus);

const numberState = metaStatus => {
  if (metaStatus === 'ENABLED') return { state: 'done' };
  return { state: ['ERROR', SIP].includes(metaStatus) ? 'problem' : 'now' };
};

const receiveState = (metaStatus, receiveOn) => {
  if (receiveOn) return { state: isNumberOff(metaStatus) ? 'problem' : 'done' };
  if (metaStatus === 'ENABLED') return { state: 'now' };
  return { state: 'blocked', blockedBy: 1 };
};

const eventsState = ({
  metaStatus,
  receiveOn,
  embeddedSignup,
  hasCallsEvent,
}) => {
  if (metaStatus === SIP) return { state: 'blocked', blockedBy: 1 };
  if (hasCallsEvent || (embeddedSignup && receiveOn)) return { state: 'done' };
  return { state: receiveOn && metaStatus === 'ENABLED' ? 'now' : 'later' };
};

const outboundState = ({ metaStatus, receiveOn, outboundOn, resourceOn }) => {
  if (!resourceOn) return { state: 'blocked', blockedBy: 'resource' };
  if (receiveOn && outboundOn) {
    return { state: isNumberOff(metaStatus) ? 'problem' : 'done' };
  }
  if (metaStatus !== 'ENABLED') return { state: 'blocked', blockedBy: 1 };
  if (!receiveOn) return { state: 'blocked', blockedBy: 2 };
  return { state: 'optional' };
};

// Recording and transcription, for calls received and made.
const captureState = ({ metaStatus, receiveOn, captureOn }) => {
  if (receiveOn && captureOn) {
    return { state: isNumberOff(metaStatus) ? 'problem' : 'done' };
  }
  if (metaStatus !== 'ENABLED') return { state: 'blocked', blockedBy: 1 };
  if (!receiveOn) return { state: 'blocked', blockedBy: 2 };
  return { state: 'optional' };
};

export const buildCallSteps = ({ sipOn = false, ...rest }) => {
  const context = sipOn ? { ...rest, metaStatus: SIP } : rest;
  const { metaStatus, receiveOn } = context;
  const steps = {
    NUMBER: numberState(metaStatus),
    RECEIVE: receiveState(metaStatus, receiveOn),
    EVENTS: eventsState(context),
    OUTBOUND: outboundState(context),
    CAPTURE: captureState(context),
  };
  const current =
    REQUIRED_STEPS.find(key => steps[key].state !== 'done') || null;

  return {
    steps,
    current,
    total: REQUIRED_STEPS.length,
    ready: REQUIRED_STEPS.filter(key => steps[key].state === 'done').length,
    isWorking: !current,
  };
};

// Steps of the calls tab of a WhatsApp Cloud API inbox
// (settingsPage/WhatsappVoiceCallsPage.vue). Each step depends on the ones
// before it, except EVENTS: Chatwoot cannot see whether the "calls" field is
// subscribed at Meta, so that step warns but never locks another one.
//
// States: done, now (do it now), later (its turn has not come, not locked),
// blocked (blockedBy = number of the step to finish, or 'resource'),
// optional, problem.
export const CALL_STEPS = ['NUMBER', 'RECEIVE', 'EVENTS', 'OUTBOUND'];
const REQUIRED_STEPS = ['NUMBER', 'RECEIVE', 'EVENTS'];

const numberState = metaStatus => {
  if (metaStatus === 'ENABLED') return { state: 'done' };
  return { state: metaStatus === 'ERROR' ? 'problem' : 'now' };
};

const receiveState = (metaStatus, receiveOn) => {
  if (receiveOn) {
    return { state: metaStatus === 'DISABLED' ? 'problem' : 'done' };
  }
  if (metaStatus === 'ENABLED') return { state: 'now' };
  return { state: 'blocked', blockedBy: 1 };
};

const eventsState = ({
  metaStatus,
  receiveOn,
  embeddedSignup,
  hasCallsEvent,
}) => {
  if (hasCallsEvent || (embeddedSignup && receiveOn)) return { state: 'done' };
  return { state: receiveOn && metaStatus === 'ENABLED' ? 'now' : 'later' };
};

const outboundState = ({ metaStatus, receiveOn, outboundOn, resourceOn }) => {
  if (!resourceOn) return { state: 'blocked', blockedBy: 'resource' };
  if (receiveOn && outboundOn) {
    return { state: metaStatus === 'DISABLED' ? 'problem' : 'done' };
  }
  if (metaStatus !== 'ENABLED') return { state: 'blocked', blockedBy: 1 };
  if (!receiveOn) return { state: 'blocked', blockedBy: 2 };
  return { state: 'optional' };
};

export const buildCallSteps = context => {
  const { metaStatus, receiveOn } = context;
  const steps = {
    NUMBER: numberState(metaStatus),
    RECEIVE: receiveState(metaStatus, receiveOn),
    EVENTS: eventsState(context),
    OUTBOUND: outboundState(context),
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

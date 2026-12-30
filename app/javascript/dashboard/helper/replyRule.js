import { isAIAssigneeType } from 'dashboard/helper/agentHelper';
import { isWaitingToBeTaken } from 'dashboard/helper/pendingRule';

// Same rule as Conversations::ReplyRule on the server: with "Só o atribuído
// responde" (account setting reply_only_assignee, on unless turned off) only
// the person the conversation is assigned to answers the customer. Private
// notes stay free.
export const IDLE_CHOICES = [15, 30, 60, 120];

export const isReplyRuleOn = settings =>
  settings?.reply_only_assignee !== false;

// Minutes the customer waits before others can take the conversation; null = off.
export const idleMinutesOf = settings => {
  const minutes = Number(settings?.assignee_idle_minutes);
  return IDLE_CHOICES.includes(minutes) ? minutes : null;
};

// The people who also answer the conversation next to its assignee
// ("Também atendem", meta.co_assignees).
export const coAssigneesOf = chat => chat?.meta?.co_assignees || [];

// Assigned to the person or answered by them next to the assignee.
export const isAnsweredBy = (chat, userId) => {
  if (!chat || !userId) return false;
  const assignee = chat.meta?.assignee;
  const isPerson = !isAIAssigneeType(chat.meta?.assignee_type);
  if (assignee && isPerson && assignee.id === userId) return true;
  return coAssigneesOf(chat).some(person => person.id === userId);
};

export const personAssigneeOf = chat => {
  const assignee = chat?.meta?.assignee;
  if (!assignee || isAIAssigneeType(chat?.meta?.assignee_type)) return null;
  return assignee;
};

// Invited and still to answer ("Aceitar" or "Recusar", meta.invited_people).
export const invitedPeopleOf = chat => chat?.meta?.invited_people || [];

export const isGuestOf = (chat, userId) =>
  coAssigneesOf(chat).some(person => person.id === userId);

// The person it is assigned to, who passes it on and invites others.
export const isResponsibleFor = (chat, userId) =>
  !!userId && personAssigneeOf(chat)?.id === userId;

// Nobody answers for it, so nobody has to transfer it: the rule is off, no
// person has it, or it waits to be taken.
export const hasNobodyAnswering = (chat, settings) =>
  !isReplyRuleOn(settings) ||
  !personAssigneeOf(chat) ||
  isWaitingToBeTaken(chat, settings);

// Transfers it, invites and takes guests out.
export const canManageAttendance = ({
  settings,
  chat,
  userId,
  isAdmin = false,
}) =>
  hasNobodyAnswering(chat, settings) ||
  isAdmin ||
  isResponsibleFor(chat, userId);

// Resolves, snoozes, blocks and reopens it. Anyone reopens a resolved one, and
// nothing else with it. status: what it becomes; none for the button that
// changes to the other one.
export const canChangeStatusOf = (
  { settings, chat, userId, isAdmin = false },
  status
) =>
  !chat ||
  hasNobodyAnswering(chat, settings) ||
  (chat.status === 'resolved' &&
    (!status || status === 'open' || status === 'resolved')) ||
  isAdmin ||
  isAnsweredBy(chat, userId);

// Why this person cannot answer the customer, or null when they can.
//   reason      'pending' (waits for a person to take it, helper/pendingRule),
//               'unassigned' (only the AI answers) or 'assigned_to_other'
//   assigneeName who has it
//   isIdle      the customer waited longer than the account allows
//   canTake     a button takes it for this person (nobody has it, the idle
//               time passed, or an administrator, who can always pass it on)
//   idleMinutes the idle time of the account, null when off
export const replyLockOf = ({
  settings,
  chat,
  userId,
  isAdmin = false,
  now = Date.now(),
}) => {
  if (!chat) return null;

  const assignee = personAssigneeOf(chat);
  const idleMinutes = idleMinutesOf(settings);
  // Also for its assignee, whom the system chose, and with "Só o atribuído responde" off.
  if (isWaitingToBeTaken(chat, settings)) {
    return {
      reason: 'pending',
      assigneeName: assignee?.name || '',
      isIdle: false,
      canTake: true,
      idleMinutes,
    };
  }
  if (!isReplyRuleOn(settings)) return null;
  if (assignee && isAnsweredBy(chat, userId)) return null;

  if (!assignee) {
    return {
      reason: 'unassigned',
      assigneeName: '',
      isIdle: false,
      canTake: true,
      idleMinutes,
    };
  }

  const waitingSince = Number(chat.waiting_since) || 0;
  const isIdle =
    !!idleMinutes &&
    waitingSince > 0 &&
    now / 1000 - waitingSince >= idleMinutes * 60;
  return {
    reason: 'assigned_to_other',
    assigneeName: assignee.name || '',
    isIdle,
    canTake: isAdmin || isIdle,
    idleMinutes,
  };
};

import {
  isPendingRuleOn,
  isWaitingToBeTaken,
  startingStatus,
  teamStatusFilter,
  teamStatusesOf,
} from '../pendingRule';

const ON = { new_conversations_pending: true };
const chatOf = (extra = {}) => ({
  status: 'pending',
  meta: { channel: 'Channel::Whatsapp' },
  ...extra,
});

describe('pendingRule', () => {
  it('is off unless the administrator turns it on', () => {
    expect(isPendingRuleOn(undefined)).toBe(false);
    expect(isPendingRuleOn({})).toBe(false);
    expect(isPendingRuleOn({ new_conversations_pending: false })).toBe(false);
    expect(isPendingRuleOn(ON)).toBe(true);
  });

  it('says a pending conversation waits to be taken only with the rule on', () => {
    expect(isWaitingToBeTaken(chatOf(), ON)).toBe(true);
    expect(isWaitingToBeTaken(chatOf(), {})).toBe(false);
    expect(isWaitingToBeTaken(chatOf({ status: 'open' }), ON)).toBe(false);
    expect(isWaitingToBeTaken(undefined, ON)).toBe(false);
  });

  it('leaves WhatsApp groups, emails and phone calls as they are', () => {
    expect(isWaitingToBeTaken(chatOf({ group_chat: true }), ON)).toBe(false);
    ['Channel::Email', 'Channel::TwilioVoice'].forEach(channel => {
      expect(isWaitingToBeTaken(chatOf({ meta: { channel } }), ON)).toBe(false);
    });
  });

  it('starts the lists with the new conversations in sight', () => {
    [undefined, null, '', 'open', 'active'].forEach(saved => {
      expect(startingStatus(saved, ON)).toBe('all');
    });
    ['resolved', 'pending', 'snoozed', 'all'].forEach(saved => {
      expect(startingStatus(saved, ON)).toBe(saved);
    });
  });

  it('starts a list of what is left to answer without the resolved ones', () => {
    const teamOnly = { teamOnly: true };
    expect(startingStatus(undefined, ON, teamOnly)).toBe('active');
    expect(startingStatus('open', ON, teamOnly)).toBe('active');
    expect(startingStatus('all', ON, teamOnly)).toBe('all');
    expect(startingStatus('active', {}, teamOnly)).toBe('open');
  });

  it('gives the lists of the cards the statuses the cards count', () => {
    expect(teamStatusFilter(ON)).toBe('active');
    expect(teamStatusFilter({})).toBe('open');
  });

  it('counts the pending ones as work of the team only with the rule on', () => {
    expect(teamStatusesOf(ON)).toEqual(['open', 'pending']);
    expect(teamStatusesOf({})).toEqual(['open']);
  });

  it('keeps the lists as they were with the rule off', () => {
    expect(startingStatus(undefined, {})).toBe('open');
    expect(startingStatus('active', {})).toBe('open');
    expect(startingStatus('all', {})).toBe('all');
  });
});

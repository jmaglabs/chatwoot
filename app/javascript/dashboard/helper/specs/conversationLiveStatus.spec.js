import {
  isAiActivityActive,
  aiActivityText,
  otherViewers,
  viewersText,
  concurrentReplyWarning,
} from '../conversationLiveStatus';

const NOW = 1766188800;
const nowMs = NOW * 1000;
const ai = (state, extra = {}) => ({
  state,
  tool: 'Consultar pedido',
  agent_name: 'Assistente Demo',
  expires_at: NOW + 30,
  ...extra,
});
const agent = (id, name) => ({ id, type: 'user', name, available_name: name });

describe('conversationLiveStatus helper', () => {
  describe('isAiActivityActive', () => {
    it('is on until expires_at', () => {
      expect(isAiActivityActive(ai('typing'), nowMs)).toBe(true);
      expect(isAiActivityActive(ai('typing', { expires_at: NOW }), nowMs)).toBe(
        false
      );
    });

    it('is off without activity or with an unknown state', () => {
      expect(isAiActivityActive(null, nowMs)).toBe(false);
      expect(isAiActivityActive(ai('dreaming'), nowMs)).toBe(false);
    });
  });

  describe('aiActivityText', () => {
    it('describes each state near the reply box', () => {
      expect(aiActivityText(ai('reading'))).toEqual([
        'CONVERSATION.LIVE_STATUS.AI.READING',
        { tool: 'Consultar pedido' },
      ]);
      expect(aiActivityText(ai('tool'))[0]).toBe(
        'CONVERSATION.LIVE_STATUS.AI.TOOL'
      );
      expect(aiActivityText(ai('typing'))[0]).toBe(
        'CONVERSATION.LIVE_STATUS.AI.TYPING'
      );
    });

    it('uses the short texts in the list', () => {
      expect(aiActivityText(ai('tool'), { list: true })[0]).toBe(
        'CONVERSATION.LIVE_STATUS.LIST.TOOL'
      );
    });

    it('says typing when a tool has no name', () => {
      expect(aiActivityText(ai('tool', { tool: null }))[0]).toBe(
        'CONVERSATION.LIVE_STATUS.AI.TYPING'
      );
    });

    it('is empty without activity', () => {
      expect(aiActivityText(null)).toBeNull();
      expect(aiActivityText(ai('dreaming'))).toBeNull();
    });
  });

  describe('viewers', () => {
    const viewers = [agent(7, 'Eu'), agent(8, 'Ana'), agent(9, 'Bruno')];

    it('never lists yourself', () => {
      expect(otherViewers(viewers, 7).map(v => v.id)).toEqual([8, 9]);
    });

    it('builds one, two and many names', () => {
      expect(viewersText([agent(8, 'Ana')])).toEqual([
        'CONVERSATION.LIVE_STATUS.VIEWERS.ONE',
        { user: 'Ana' },
      ]);
      expect(viewersText([agent(8, 'Ana'), agent(9, 'Bruno')])).toEqual([
        'CONVERSATION.LIVE_STATUS.VIEWERS.TWO',
        { user: 'Ana', secondUser: 'Bruno' },
      ]);
      expect(viewersText(viewers)).toEqual([
        'CONVERSATION.LIVE_STATUS.VIEWERS.MULTIPLE',
        { user: 'Eu', count: 2 },
      ]);
      expect(viewersText([])).toBeNull();
    });
  });

  describe('concurrentReplyWarning', () => {
    const base = {
      messages: [],
      currentUserId: 7,
      composeStartedAt: NOW,
      typingUsers: [],
      aiActivity: null,
      nowMs,
    };
    const reply = (sender, extra = {}) => ({
      message_type: 1,
      private: false,
      created_at: NOW + 5,
      sender,
      ...extra,
    });

    it('is null when nobody else is answering', () => {
      expect(concurrentReplyWarning(base)).toBeNull();
    });

    it('names the agent who replied after you started writing', () => {
      expect(
        concurrentReplyWarning({
          ...base,
          messages: [reply(agent(8, 'Ana'))],
        })
      ).toEqual(['CONVERSATION.LIVE_STATUS.CONFIRM.REPLIED', { user: 'Ana' }]);
    });

    it('tells when the AI or someone without a name replied', () => {
      expect(
        concurrentReplyWarning({
          ...base,
          messages: [reply({ id: 3, type: 'agent_bot', name: 'Bot' })],
        })[0]
      ).toBe('CONVERSATION.LIVE_STATUS.CONFIRM.AI_REPLIED');
      expect(
        concurrentReplyWarning({ ...base, messages: [reply(null)] })[0]
      ).toBe('CONVERSATION.LIVE_STATUS.CONFIRM.OTHER_REPLIED');
    });

    it('ignores your own replies, private notes, incoming and older messages', () => {
      expect(
        concurrentReplyWarning({
          ...base,
          messages: [
            reply(agent(7, 'Eu')),
            reply(agent(8, 'Ana'), { private: true }),
            reply({ id: 2, type: 'contact' }, { message_type: 0 }),
            reply(agent(8, 'Ana'), { created_at: NOW - 1 }),
          ],
        })
      ).toBeNull();
    });

    it('warns when another agent is typing, but not for a contact', () => {
      expect(
        concurrentReplyWarning({
          ...base,
          typingUsers: [{ id: 2, type: 'contact', name: 'Cliente' }],
        })
      ).toBeNull();
      expect(
        concurrentReplyWarning({
          ...base,
          typingUsers: [agent(7, 'Eu'), agent(8, 'Ana')],
        })
      ).toEqual(['CONVERSATION.LIVE_STATUS.CONFIRM.TYPING', { user: 'Ana' }]);
    });

    it('warns while the AI is working, not after it expired', () => {
      expect(
        concurrentReplyWarning({ ...base, aiActivity: ai('reading') })[0]
      ).toBe('CONVERSATION.LIVE_STATUS.CONFIRM.AI_WORKING');
      expect(
        concurrentReplyWarning({
          ...base,
          aiActivity: ai('typing', { expires_at: NOW - 1 }),
        })
      ).toBeNull();
    });

    it('never warns on a private note', () => {
      expect(
        concurrentReplyWarning({
          ...base,
          isPrivate: true,
          aiActivity: ai('typing'),
          messages: [reply(agent(8, 'Ana'))],
        })
      ).toBeNull();
    });
  });
});

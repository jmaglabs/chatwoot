import {
  extractChangedAccountUserValues,
  generateTranslationPayload,
  generateLogActionKey,
  auditLogFiltersFromQuery,
  buildAuditLogRouteQuery,
} from '../auditlogHelper'; // import the functions

describe('Helper functions', () => {
  const agentList = [
    { id: 1, name: 'Agent 1' },
    { id: 2, name: 'Agent 2' },
    { id: 3, name: 'Agent 3' },
  ];

  describe('extractChangedAccountUserValues', () => {
    it('should correctly extract values when role is changed', () => {
      const changes = {
        role: [0, 1],
      };
      const { changes: extractedChanges, values } =
        extractChangedAccountUserValues(changes);
      expect(extractedChanges).toEqual(['role']);
      expect(values).toEqual(['administrator']);
    });

    it('should correctly extract values when availability is changed', () => {
      const changes = {
        availability: [0, 2],
      };
      const { changes: extractedChanges, values } =
        extractChangedAccountUserValues(changes);
      expect(extractedChanges).toEqual(['availability']);
      expect(values).toEqual(['busy']);
    });

    it('should correctly extract values when both are changed', () => {
      const changes = {
        role: [1, 0],
        availability: [1, 2],
      };
      const { changes: extractedChanges, values } =
        extractChangedAccountUserValues(changes);
      expect(extractedChanges).toEqual(['role', 'availability']);
      expect(values).toEqual(['agent', 'busy']);
    });
  });

  describe('AI agents of an inbox', () => {
    const link = action => ({
      auditable_type: 'CrmAiAgentInbox',
      action,
      user_id: 1,
      auditable_id: 40,
      audited_changes: { crm_ai_agent_id: 3, inbox_id: 7 },
    });

    it('names the agent and the inbox when one is linked or removed', () => {
      expect(generateLogActionKey(link('create'))).toBe(
        'AUDIT_LOGS.CRM_AI_AGENT_INBOX.ADD'
      );
      expect(generateLogActionKey(link('destroy'))).toBe(
        'AUDIT_LOGS.CRM_AI_AGENT_INBOX.REMOVE'
      );
      expect(
        generateTranslationPayload(link('create'), agentList)
      ).toMatchObject({ agentName: 'Agent 1', aiAgentId: 3, inboxId: 7 });
    });

    it('names the router and the inbox when one is linked or removed', () => {
      const router = action => ({
        ...link(action),
        auditable_type: 'CrmAiRouterInbox',
        audited_changes: { crm_ai_router_id: 2, inbox_id: 7 },
      });
      expect(generateLogActionKey(router('create'))).toBe(
        'AUDIT_LOGS.CRM_AI_ROUTER_INBOX.ADD'
      );
      expect(generateLogActionKey(router('destroy'))).toBe(
        'AUDIT_LOGS.CRM_AI_ROUTER_INBOX.REMOVE'
      );
      expect(
        generateTranslationPayload(router('create'), agentList)
      ).toMatchObject({ agentName: 'Agent 1', aiRouterId: 2, inboxId: 7 });
    });

    it('tells a change of the reply limit from the other changes of an inbox', () => {
      const item = {
        auditable_type: 'Inbox',
        action: 'update',
        user_id: 1,
        auditable_id: 7,
        audited_changes: { ai_reply_limit: [20, 15] },
      };
      expect(generateLogActionKey(item)).toBe(
        'AUDIT_LOGS.INBOX.AI_REPLY_LIMIT'
      );
      expect(generateTranslationPayload(item, agentList)).toMatchObject({
        id: 7,
        from: 20,
        to: 15,
      });
      expect(
        generateLogActionKey({
          ...item,
          audited_changes: { name: ['a', 'b'] },
        })
      ).toBe('AUDIT_LOGS.INBOX.EDIT');
    });
  });

  describe('generateTranslationPayload', () => {
    it('should handle AccountUser create', () => {
      const auditLogItem = {
        auditable_type: 'AccountUser',
        action: 'create',
        user_id: 1,
        auditable_id: 123,
        audited_changes: {
          user_id: 2,
          role: 1,
        },
      };

      const payload = generateTranslationPayload(auditLogItem, agentList);
      expect(payload).toEqual({
        agentName: 'Agent 1',
        id: 123,
        invitee: 'Agent 2',
        role: 'administrator',
      });
    });

    it('should handle AccountUser update', () => {
      const auditLogItem = {
        auditable_type: 'AccountUser',
        action: 'update',
        user_id: 1,
        auditable_id: 123,
        audited_changes: {
          user_id: 2,
          role: [1, 0],
          availability: [0, 2],
        },
        auditable: {
          user_id: 3,
        },
      };

      const payload = generateTranslationPayload(auditLogItem, agentList);
      expect(payload).toEqual({
        agentName: 'Agent 1',
        id: 123,
        user: 'Agent 3',
        attributes: ['role', 'availability'],
        values: ['agent', 'busy'],
      });
    });

    it('should handle InboxMember or TeamMember', () => {
      const auditLogItemInboxMember = {
        auditable_type: 'InboxMember',
        action: 'create',
        audited_changes: {
          user_id: 2,
        },
        user_id: 1,
        auditable_id: 789,
      };

      const payloadInboxMember = generateTranslationPayload(
        auditLogItemInboxMember,
        agentList
      );
      expect(payloadInboxMember).toEqual({
        agentName: 'Agent 1',
        id: 789,
        user: 'Agent 2',
      });

      const auditLogItemTeamMember = {
        auditable_type: 'TeamMember',
        action: 'create',
        audited_changes: {
          user_id: 3,
        },
        user_id: 1,
        auditable_id: 789,
      };

      const payloadTeamMember = generateTranslationPayload(
        auditLogItemTeamMember,
        agentList
      );
      expect(payloadTeamMember).toEqual({
        agentName: 'Agent 1',
        id: 789,
        user: 'Agent 3',
      });
    });

    it('should handle Message destroy with the conversation display id', () => {
      const auditLogItem = {
        auditable_type: 'Message',
        action: 'destroy',
        user_id: 1,
        auditable_id: 55123,
        audited_changes: {
          display_id: 1234,
        },
      };

      const payload = generateTranslationPayload(auditLogItem, agentList);
      expect(payload).toEqual({
        agentName: 'Agent 1',
        id: 55123,
        conversationId: 1234,
      });
    });

    it('should handle generic case like Team create', () => {
      const auditLogItem = {
        auditable_type: 'Team',
        action: 'create',
        user_id: 1,
        auditable_id: 456,
      };

      const payload = generateTranslationPayload(auditLogItem, agentList);
      expect(payload).toEqual({
        agentName: 'Agent 1',
        id: 456,
      });
    });
  });

  describe('generateLogActionKey', () => {
    it('names the revealed WhatsApp secret without its value', () => {
      const auditLogItem = {
        auditable_type: 'Inbox',
        action: 'secret_revealed',
        user_id: 1,
        auditable_id: 6,
        audited_changes: { field: 'api_key' },
      };

      expect(generateLogActionKey(auditLogItem)).toEqual(
        'AUDIT_LOGS.INBOX.SECRET_REVEALED_API_KEY'
      );
      expect(generateTranslationPayload(auditLogItem, agentList).id).toBe(6);
    });

    it('should generate correct action key when user updates self', () => {
      const auditLogItem = {
        auditable_type: 'AccountUser',
        action: 'update',
        user_id: 1,
        auditable: {
          user_id: 1,
        },
      };

      const logActionKey = generateLogActionKey(auditLogItem);
      expect(logActionKey).toEqual('AUDIT_LOGS.ACCOUNT_USER.EDIT.SELF');
    });

    it('should generate correct action key when user updates other agent', () => {
      const auditLogItem = {
        auditable_type: 'AccountUser',
        action: 'update',
        user_id: 1,
        auditable: {
          user_id: 2,
        },
      };

      const logActionKey = generateLogActionKey(auditLogItem);
      expect(logActionKey).toEqual('AUDIT_LOGS.ACCOUNT_USER.EDIT.OTHER');
    });

    it('labels the bots private notes option apart from other account edits', () => {
      const item = changes => ({
        auditable_type: 'Account',
        action: 'update',
        audited_changes: changes,
      });

      expect(
        generateLogActionKey(item({ bots_read_private_notes: [true, false] }))
      ).toEqual('AUDIT_LOGS.ACCOUNT.BOTS_PRIVATE_NOTES_OFF');
      expect(
        generateLogActionKey(item({ bots_read_private_notes: [false, true] }))
      ).toEqual('AUDIT_LOGS.ACCOUNT.BOTS_PRIVATE_NOTES_ON');
      expect(generateLogActionKey(item({ name: ['Old', 'New'] }))).toEqual(
        'AUDIT_LOGS.ACCOUNT.EDIT'
      );
    });

    it('labels a super admin sign in like any user sign in', () => {
      expect(
        generateLogActionKey({
          auditable_type: 'SuperAdmin',
          action: 'sign_in',
        })
      ).toEqual('AUDIT_LOGS.USER_ACTION.SIGN_IN');
    });

    it('should generate correct action key when a message is deleted', () => {
      const auditLogItem = {
        auditable_type: 'Message',
        action: 'destroy',
        user_id: 1,
        auditable_id: 42,
      };

      const logActionKey = generateLogActionKey(auditLogItem);
      expect(logActionKey).toEqual('AUDIT_LOGS.MESSAGE.DELETE');
    });

    it('should generate correct action key when updating a deleted user', () => {
      const auditLogItem = {
        auditable_type: 'AccountUser',
        action: 'update',
        user_id: 1,
        auditable: null,
      };

      const logActionKey = generateLogActionKey(auditLogItem);
      expect(logActionKey).toEqual('AUDIT_LOGS.ACCOUNT_USER.EDIT.DELETED');
    });
  });

  describe('conversation PDF exports', () => {
    it.each([
      ['export_pdf', 'AUDIT_LOGS.CONVERSATION.EXPORT_PDF'],
      ['export_download', 'AUDIT_LOGS.CONVERSATION.EXPORT_DOWNLOAD'],
    ])(
      'describes %s with the conversation and export numbers',
      (action, key) => {
        const item = {
          auditable_type: 'Conversation',
          auditable_id: 901,
          action,
          user_id: 1,
          audited_changes: { display_id: 77, export_id: 5 },
        };

        expect(generateLogActionKey(item)).toBe(key);
        expect(generateTranslationPayload(item, agentList)).toEqual({
          agentName: 'Agent 1',
          id: 77,
          exportId: 5,
        });
      }
    );
  });

  describe('personal data exports (LGPD)', () => {
    it.each([
      ['person_export', 'AUDIT_LOGS.CONTACT.PERSON_EXPORT'],
      ['person_export_download', 'AUDIT_LOGS.CONTACT.PERSON_EXPORT_DOWNLOAD'],
    ])('describes %s with the contact and export numbers', (action, key) => {
      const item = {
        auditable_type: 'Contact',
        auditable_id: 12,
        action,
        user_id: 1,
        audited_changes: { export_id: 5, include_internal: true },
      };

      expect(generateLogActionKey(item)).toBe(key);
      expect(generateTranslationPayload(item, agentList)).toEqual({
        agentName: 'Agent 1',
        id: 12,
        exportId: 5,
      });
    });
  });

  describe('MCP calls of a bot', () => {
    const mcpCall = changes => ({
      auditable_type: 'AgentBot',
      auditable_id: 9,
      action: 'mcp_call',
      user_id: null,
      audited_changes: changes,
    });

    it('names the bot, the tool and the conversation', () => {
      const item = mcpCall({
        bot_name: 'Claude',
        tool: 'send_message',
        ok: true,
        conversation_id: 42,
      });
      expect(generateLogActionKey(item)).toBe(
        'AUDIT_LOGS.AGENT_BOT.MCP_CALL_CONVERSATION'
      );
      expect(generateTranslationPayload(item, agentList)).toMatchObject({
        botName: 'Claude',
        tool: 'send_message',
        conversationId: 42,
      });
    });

    it('marks refused calls without a conversation', () => {
      const item = mcpCall({
        bot_name: 'Codex',
        tool: 'list_inboxes',
        ok: false,
      });
      expect(generateLogActionKey(item)).toBe(
        'AUDIT_LOGS.AGENT_BOT.MCP_CALL_FAILED'
      );
    });
  });

  describe('access of an external AI to the AI agents', () => {
    const entry = (action, changes) => ({
      auditable_type: 'CrmAiMcpAccess',
      auditable_id: 7,
      action,
      user_id: 1,
      audited_changes: changes,
    });

    it.each([
      ['create', { name: 'Claude', revoked_at: null }, 'ADD', 'Claude'],
      ['update', { can_test: [false, true] }, 'EDIT', '#7'],
      ['update', { revoked_at: [null, '2026-12-18'] }, 'REVOKE', '#7'],
    ])('names who did %s with %o', (action, changes, key, accessName) => {
      const item = entry(action, changes);
      expect(generateLogActionKey(item)).toBe(
        `AUDIT_LOGS.CRM_AI_MCP_ACCESS.${key}`
      );
      expect(generateTranslationPayload(item, agentList)).toMatchObject({
        agentName: 'Agent 1',
        accessName,
      });
    });

    it.each([
      [{ ok: true }, 'CALL'],
      [{ ok: false }, 'CALL_FAILED'],
      [{ ok: true, agent_id: 3, agent_name: 'Luna' }, 'CALL_AGENT'],
      [{ ok: false, agent_id: 3, agent_name: 'Luna' }, 'CALL_AGENT_FAILED'],
      [{ ok: true, article_id: 5 }, 'CALL_ARTICLE'],
      [{ ok: false, article_id: 5 }, 'CALL_ARTICLE_FAILED'],
    ])('says what the AI did: %o', (changes, key) => {
      const item = entry('mcp_call', {
        access_name: 'Claude',
        tool: 'save_ai_agent_draft',
        ...changes,
      });
      expect(generateLogActionKey(item)).toBe(
        `AUDIT_LOGS.CRM_AI_MCP_ACCESS.${key}`
      );
      expect(generateTranslationPayload(item, agentList)).toMatchObject({
        accessName: 'Claude',
        tool: 'save_ai_agent_draft',
        aiAgentName: changes.agent_name,
        articleId: changes.article_id,
      });
    });

    it.each([
      [{ ok: true, reply_limit: [20, 8] }, 'CALL_INBOX', 20, 8],
      [{ ok: false }, 'CALL_INBOX_FAILED', undefined, undefined],
    ])(
      'says which inbox limit the AI changed: %o',
      (changes, key, from, to) => {
        const item = entry('mcp_call', {
          access_name: 'Claude',
          tool: 'set_inbox_ai_reply_limit',
          inbox_id: 2,
          inbox_name: 'Loja',
          ...changes,
        });
        expect(generateLogActionKey(item)).toBe(
          `AUDIT_LOGS.CRM_AI_MCP_ACCESS.${key}`
        );
        expect(generateTranslationPayload(item, agentList)).toMatchObject({
          accessName: 'Claude',
          inboxName: 'Loja',
          from,
          to,
        });
      }
    );
  });

  describe('AI budget changes', () => {
    const budgetChange = (userId, action = 'update') => ({
      auditable_type: 'CrmAiSetting',
      auditable_id: 4,
      action,
      user_id: userId,
      audited_changes: { monthly_budget_cents: [10000, 15000] },
    });

    it('names the platform administrator when the author is not an agent', () => {
      expect(generateLogActionKey(budgetChange(999), agentList)).toBe(
        'AUDIT_LOGS.CRM_AI_SETTING.EDIT_BY_PLATFORM'
      );
      expect(generateLogActionKey(budgetChange(999, 'create'), agentList)).toBe(
        'AUDIT_LOGS.CRM_AI_SETTING.EDIT_BY_PLATFORM'
      );
    });

    it('names the agent when the author is one of them', () => {
      expect(generateLogActionKey(budgetChange(1), agentList)).toBe(
        'AUDIT_LOGS.CRM_AI_SETTING.EDIT'
      );
      expect(generateTranslationPayload(budgetChange(1), agentList)).toEqual({
        agentName: 'Agent 1',
        id: 4,
      });
    });

    it('lets the AI budget be picked as an event type', () => {
      expect(auditLogFiltersFromQuery({ type: 'CrmAiSetting' })).toEqual({
        page: 1,
        types: ['CrmAiSetting'],
      });
    });
  });

  it.each([
    ['create', 'ADD'],
    ['update', 'EDIT'],
    ['destroy', 'DELETE'],
  ])('says the key of an AI provider changed: %s', (action, key) => {
    const item = {
      auditable_type: 'CrmAiProviderKey',
      auditable_id: 4,
      action,
      user_id: 1,
      audited_changes: { provider: 'openai', api_key_hint: 'f4k3' },
    };

    expect(generateLogActionKey(item, agentList)).toBe(
      `AUDIT_LOGS.CRM_AI_PROVIDER_KEY.${key}`
    );
    expect(
      auditLogFiltersFromQuery({ type: 'CrmAiProviderKey' }).types
    ).toEqual(['CrmAiProviderKey']);
  });

  describe('account modules switched in Super Admin', () => {
    const modulesChange = (before, after, enabled, disabled) => ({
      auditable_type: 'Account',
      auditable_id: 4,
      action: 'update',
      user_id: 99,
      audited_changes: {
        modules: [before, after],
        enabled,
        disabled,
        super_admin: 'Admin Teste',
      },
    });
    const names = { ai_agents: 'Agentes de IA', crm_ads: 'Anúncios' };
    const translate = name => names[name] || name;

    it('names the super admin and the modules turned off', () => {
      const item = modulesChange(
        ['ai_agents', 'crm_ads'],
        ['crm_ads'],
        [],
        ['ai_agents']
      );
      expect(generateLogActionKey(item)).toBe('AUDIT_LOGS.ACCOUNT.MODULES_OFF');
      expect(
        generateTranslationPayload(item, agentList, translate)
      ).toMatchObject({
        agentName: 'Admin Teste',
        enabled: '',
        disabled: 'Agentes de IA',
      });
    });

    it('tells apart modules turned on, and both at once', () => {
      const on = modulesChange([], ['crm_ads'], ['crm_ads'], []);
      const both = modulesChange(
        ['ai_agents'],
        ['crm_ads'],
        ['crm_ads'],
        ['ai_agents']
      );
      expect(generateLogActionKey(on)).toBe('AUDIT_LOGS.ACCOUNT.MODULES_ON');
      expect(generateLogActionKey(both)).toBe(
        'AUDIT_LOGS.ACCOUNT.MODULES_BOTH'
      );
      expect(
        generateTranslationPayload(both, agentList, translate)
      ).toMatchObject({ enabled: 'Anúncios', disabled: 'Agentes de IA' });
    });

    it('keeps the plain account update for other account changes', () => {
      const item = {
        auditable_type: 'Account',
        auditable_id: 4,
        action: 'update',
        user_id: 1,
        audited_changes: { name: ['Old', 'New'] },
      };
      expect(generateLogActionKey(item)).toBe('AUDIT_LOGS.ACCOUNT.EDIT');
      expect(generateTranslationPayload(item, agentList).agentName).toBe(
        'Agent 1'
      );
    });
  });

  describe('#auditLogFiltersFromQuery', () => {
    it('maps route query params to API filters', () => {
      expect(
        auditLogFiltersFromQuery({
          page: '2',
          q: 'jane',
          type: 'Inbox',
          sort: 'asc',
          since: '100',
          until: '200',
        })
      ).toEqual({
        page: 2,
        q: 'jane',
        types: ['Inbox'],
        sort: 'asc',
        since: 100,
        until: 200,
      });
    });

    it('defaults to page 1 and drops unknown values', () => {
      expect(
        auditLogFiltersFromQuery({ sort: 'sideways', range: 'last7days' })
      ).toEqual({ page: 1 });
    });

    it('ignores a half open date window', () => {
      expect(auditLogFiltersFromQuery({ since: '100' })).toEqual({ page: 1 });
    });
  });

  describe('#buildAuditLogRouteQuery', () => {
    it('drops blank values', () => {
      expect(
        buildAuditLogRouteQuery({
          q: '',
          type: 'Inbox',
          range: 'last7days',
          page: undefined,
        })
      ).toEqual({ type: 'Inbox', range: 'last7days' });
    });
  });
});

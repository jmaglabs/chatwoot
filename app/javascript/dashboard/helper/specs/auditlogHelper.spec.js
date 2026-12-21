import {
  extractChangedAccountUserValues,
  generateTranslationPayload,
  generateLogActionKey,
  auditLogFiltersFromQuery,
  buildAuditLogRouteQuery,
  EVENT_TYPE_GROUPS,
  localizeAccountUserPayload,
  formatAuditLogTime,
} from '../auditlogHelper'; // import the functions
import en from '../../i18n/locale/en/auditLogs.json';
import ptBR from '../../i18n/locale/pt_BR/auditLogs.json';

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

    it('tells when "digitando…" for the customer was turned on or off', () => {
      const item = {
        auditable_type: 'Inbox',
        action: 'update',
        user_id: 1,
        auditable_id: 7,
        audited_changes: { ai_typing_indicator: [false, true] },
      };
      expect(generateLogActionKey(item)).toBe(
        'AUDIT_LOGS.INBOX.AI_TYPING_INDICATOR_ON'
      );
      expect(
        generateLogActionKey({
          ...item,
          audited_changes: { ai_typing_indicator: [true, false] },
        })
      ).toBe('AUDIT_LOGS.INBOX.AI_TYPING_INDICATOR_OFF');
      expect(generateTranslationPayload(item, agentList)).toMatchObject({
        agentName: 'Agent 1',
        id: 7,
      });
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

  describe('blacklist', () => {
    it.each([
      ['blacklist_add', false, 'AUDIT_LOGS.CONTACT.BLACKLIST_ADD'],
      ['blacklist_remove', false, 'AUDIT_LOGS.CONTACT.BLACKLIST_REMOVE'],
      ['blacklist_remove', true, 'AUDIT_LOGS.CONTACT.BLACKLIST_REMOVE_DELETED'],
    ])('describes %s (deleted contact: %s)', (action, isDeleted, key) => {
      const item = {
        auditable_type: 'Contact',
        auditable_id: isDeleted ? null : 12,
        action,
        user_id: 1,
        audited_changes: {},
      };

      expect(generateLogActionKey(item)).toBe(key);
    });
  });

  describe('AI blocked for a contact', () => {
    it.each([
      ['ai_block', {}, 'AUDIT_LOGS.CONTACT.AI_BLOCK'],
      ['ai_block', { source: 'bulk' }, 'AUDIT_LOGS.CONTACT.AI_BLOCK_BULK'],
      ['ai_unblock', {}, 'AUDIT_LOGS.CONTACT.AI_UNBLOCK'],
      ['ai_unblock', { source: 'bulk' }, 'AUDIT_LOGS.CONTACT.AI_UNBLOCK_BULK'],
    ])('describes %s %o', (action, changes, key) => {
      const item = {
        auditable_type: 'Contact',
        auditable_id: 12,
        action,
        user_id: 1,
        audited_changes: changes,
      };

      expect(generateLogActionKey(item)).toBe(key);
    });
  });

  describe('anonymization and retention (LGPD)', () => {
    const anonymized = source => ({
      auditable_type: 'Contact',
      auditable_id: 12,
      action: 'anonymize',
      user_id: source === 'manual' ? 1 : null,
      audited_changes: { source, anonymization_id: 3, counts: { messages: 4 } },
    });

    it('describes a contact anonymized by an admin or by the retention', () => {
      expect(generateLogActionKey(anonymized('manual'))).toBe(
        'AUDIT_LOGS.CONTACT.ANONYMIZE'
      );
      expect(generateLogActionKey(anonymized('retention'))).toBe(
        'AUDIT_LOGS.CONTACT.ANONYMIZE_RETENTION'
      );
      expect(
        generateTranslationPayload(anonymized('manual'), agentList)
      ).toEqual({ agentName: 'Agent 1', id: 12 });
    });

    it.each([
      [{ enabled: [false, true], months: [24, 24] }, 'ON', 24],
      [{ enabled: [true, false] }, 'OFF', undefined],
      [{ months: [24, 36] }, 'MONTHS', 36],
    ])('describes the retention change %j', (changes, suffix, months) => {
      const item = {
        auditable_type: 'Account',
        auditable_id: 2,
        action: 'lgpd_retention',
        user_id: 1,
        audited_changes: changes,
      };

      expect(generateLogActionKey(item)).toBe(
        `AUDIT_LOGS.ACCOUNT.LGPD_RETENTION_${suffix}`
      );
      expect(generateTranslationPayload(item, agentList).months).toBe(months);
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
  // Events seen in production with a blank line and no filter (20/12/2026).
  describe('events without a text of their own', () => {
    const lookup = (dict, key) =>
      key.split('.').reduce((node, part) => node?.[part], dict);
    const labels = { system: 'Sistema', super_admin: 'Super Admin' };
    const actorLabel = (kind, id) => labels[kind] ?? `Removido #${id}`;

    it.each([
      ['Account', 'create', {}, 'AUDIT_LOGS.ACCOUNT.ADD'],
      [
        'AccountUser',
        'destroy',
        { user_id: 2 },
        'AUDIT_LOGS.ACCOUNT_USER.REMOVE',
      ],
      [
        'CrmChatbot',
        'create',
        { name: 'Boas-vindas' },
        'AUDIT_LOGS.CRM_CHATBOT.ADD',
      ],
      [
        'CrmChatbot',
        'update',
        { enabled: [false, true] },
        'AUDIT_LOGS.CRM_CHATBOT.EDIT',
      ],
      [
        'CrmChatbot',
        'destroy',
        { name: 'Boas-vindas' },
        'AUDIT_LOGS.CRM_CHATBOT.DELETE',
      ],
      [
        'CrmChatbotInbox',
        'create',
        { chatbot_id: 5, inbox_id: 6 },
        'AUDIT_LOGS.CRM_CHATBOT_INBOX.ADD',
      ],
      [
        'CrmChatbotInbox',
        'destroy',
        { chatbot_id: 5, inbox_id: 6 },
        'AUDIT_LOGS.CRM_CHATBOT_INBOX.REMOVE',
      ],
      [
        'CrmAiTool',
        'create',
        { name: 'Consulta' },
        'AUDIT_LOGS.CRM_AI_TOOL.ADD',
      ],
      [
        'CrmAiTool',
        'destroy',
        { name: 'Consulta' },
        'AUDIT_LOGS.CRM_AI_TOOL.DELETE',
      ],
      ['Portal', 'create', {}, 'AUDIT_LOGS.GENERIC.ADD'],
      ['Portal', 'update', {}, 'AUDIT_LOGS.GENERIC.EDIT'],
      ['Portal', 'destroy', {}, 'AUDIT_LOGS.GENERIC.DELETE'],
      ['Portal', 'archive', {}, 'AUDIT_LOGS.GENERIC.OTHER'],
      [
        'Inbox',
        'secret_revealed',
        { field: 'novo' },
        'AUDIT_LOGS.GENERIC.OTHER',
      ],
    ])(
      'labels %s %s in English and Portuguese',
      (type, action, changes, key) => {
        const item = {
          auditable_type: type,
          action,
          auditable_id: 9,
          user_id: 1,
          audited_changes: changes,
        };
        expect(generateLogActionKey(item, agentList)).toBe(key);
        expect(lookup(en, key)).toEqual(expect.any(String));
        expect(lookup(ptBR, key)).toEqual(expect.any(String));
      }
    );

    it('never gives a blank key, whatever the event', () => {
      expect(
        generateLogActionKey({ auditable_type: 'Novo', action: 'x' })
      ).toBe('AUDIT_LOGS.GENERIC.OTHER');
    });

    it('names the chatbot, the AI tool and the removed agent', () => {
      const payload = (type, action, changes) =>
        generateTranslationPayload(
          {
            auditable_type: type,
            action,
            auditable_id: 9,
            user_id: 1,
            audited_changes: changes,
          },
          agentList,
          undefined,
          actorLabel
        );
      expect(
        payload('CrmChatbot', 'create', { name: 'Boas-vindas' }).name
      ).toBe('Boas-vindas');
      expect(
        payload('CrmChatbot', 'update', { enabled: [false, true] }).name
      ).toBe('#9');
      expect(payload('CrmAiTool', 'update', { name: ['A', 'B'] }).name).toBe(
        'B'
      );
      expect(
        payload('CrmChatbotInbox', 'create', { chatbot_id: 5, inbox_id: 6 })
      ).toMatchObject({ chatbotId: 5, inboxId: 6 });
      expect(
        payload('AccountUser', 'destroy', { user_id: 2, role: 0 }).user
      ).toBe('Agent 2');
      expect(payload('AccountUser', 'destroy', { user_id: 77 }).user).toBe(
        'Removido #77'
      );
      expect(
        payload('InboxMember', 'create', { user_id: 77, inbox_id: 6 }).user
      ).toBe('Removido #77');
    });

    it('says System, Super Admin or removed user for an author who is not an agent', () => {
      const author = (userId, userKind) =>
        generateTranslationPayload(
          {
            auditable_type: 'Account',
            action: 'create',
            auditable_id: 2,
            user_id: userId,
            user_kind: userKind,
          },
          agentList,
          undefined,
          actorLabel
        ).agentName;
      expect(author(null)).toBe('Sistema');
      expect(author(99, 'super_admin')).toBe('Super Admin');
      expect(author(98)).toBe('Removido #98');
      expect(author(1, 'super_admin')).toBe('Agent 1');
    });

    it('keeps the old fallbacks when no labels are given', () => {
      const author = userId =>
        generateTranslationPayload(
          {
            auditable_type: 'Team',
            action: 'create',
            auditable_id: 2,
            user_id: userId,
          },
          agentList
        ).agentName;
      expect(author(null)).toBe('System');
      expect(author(98)).toBe(98);
    });

    it('offers a filter for every event type, plus Other for the rest', () => {
      const types = EVENT_TYPE_GROUPS.flatMap(group => group.types);
      ['CrmChatbot', 'CrmChatbotInbox', 'CrmAiTool', 'Other'].forEach(value =>
        expect(types.map(type => type.value)).toContain(value)
      );
      types.forEach(({ key }) => {
        expect(en.AUDIT_LOGS.FILTERS.EVENT_TYPES[key]).toEqual(
          expect.any(String)
        );
        expect(ptBR.AUDIT_LOGS.FILTERS.EVENT_TYPES[key]).toEqual(
          expect.any(String)
        );
      });
      EVENT_TYPE_GROUPS.forEach(({ key }) =>
        expect(ptBR.AUDIT_LOGS.FILTERS.EVENT_TYPE_GROUPS[key]).toEqual(
          expect.any(String)
        )
      );
      expect(auditLogFiltersFromQuery({ type: 'Other' }).types).toEqual([
        'Other',
      ]);
    });

    it('names the table columns for what they hold', () => {
      expect(ptBR.AUDIT_LOGS.LIST.TABLE_HEADER).toMatchObject({
        ACTIVITY: 'Atividade',
        TIME: 'Quando (Brasília)',
      });
      expect(en.AUDIT_LOGS.LIST.TABLE_HEADER).toMatchObject({
        ACTIVITY: 'Activity',
        TIME: 'Time (Brasília)',
      });
    });
  });
});

describe('agent changes and times in the language of the page', () => {
  const ptWords = word => ptBR.AUDIT_LOGS.ACCOUNT_USER_VALUES[word];
  const fill = (text, values) =>
    text.replace(/\{(\w+)\}/g, (_, name) => values[name]);

  it('says the invite in pt-BR, lowercase, with the role translated', () => {
    const payload = generateTranslationPayload(
      {
        auditable_type: 'AccountUser',
        action: 'create',
        user_id: 1,
        audited_changes: { user_id: 2, role: 1 },
      },
      [
        { id: 1, name: 'Ana' },
        { id: 2, name: 'Beto' },
      ]
    );
    const text = fill(
      ptBR.AUDIT_LOGS.ACCOUNT_USER.ADD,
      localizeAccountUserPayload(payload, ptWords)
    );
    expect(text).toBe('Ana convidou Beto para a conta como administrador');
    expect(localizeAccountUserPayload({ role: 'agent' }, ptWords).role).toBe(
      'agente'
    );
  });

  it('translates attributes and values of an agent change, keeping other text', () => {
    expect(
      localizeAccountUserPayload(
        { attributes: ['role', 'availability'], values: ['agent', 'busy'] },
        ptWords
      )
    ).toEqual({
      attributes: ['a função', 'a disponibilidade'],
      values: ['agente', 'ocupado'],
    });
    expect(
      localizeAccountUserPayload({ values: ['Equipe A'] }, ptWords).values
    ).toEqual(['Equipe A']);
    ['ADD', 'REMOVE'].forEach(key =>
      expect(ptBR.AUDIT_LOGS.ACCOUNT_USER[key]).not.toMatch(/\} [A-Z]/)
    );
  });

  it('names the role of the account given to an agent', () => {
    const roleName = id => ({ 12: 'Vendas' })[id] || 'função excluída';
    const valuesOf = changes => {
      const { changes: attributes, values } =
        extractChangedAccountUserValues(changes);
      return localizeAccountUserPayload(
        { attributes, values },
        ptWords,
        roleName
      );
    };

    expect(valuesOf({ custom_role_id: [null, 12] })).toEqual({
      attributes: ['a função'],
      values: ['Vendas'],
    });
    expect(valuesOf({ custom_role_id: [12, 99] }).values).toEqual([
      'função excluída',
    ]);
    // Back to the fixed roles.
    expect(valuesOf({ custom_role_id: [12, null] }).values).toEqual(['agente']);
    expect(
      valuesOf({ role: [0, 1], custom_role_id: [12, null] }).values
    ).toEqual(['administrador']);
  });

  it('shows the time as dd/mm/aaaa hh:mm in Brasília time', () => {
    // 2026-12-19 18:23 UTC is 15:23 in Brasília.
    const unix = Date.UTC(2026, 11, 19, 18, 23) / 1000;
    expect(formatAuditLogTime(unix)).toBe('19/12/2026 15:23');
    // Just after midnight UTC is still the day before in Brasília.
    expect(formatAuditLogTime(Date.UTC(2027, 0, 1, 1, 5) / 1000)).toBe(
      '31/12/2026 22:05'
    );
  });
});

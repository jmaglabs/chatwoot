import en from 'dashboard/i18n/locale/en/customRole.json';
import ptBR from 'dashboard/i18n/locale/pt_BR/customRole.json';
import {
  ACTION_GROUPS,
  CONVERSATION_LEVELS,
  ROLE_TEMPLATES,
  setConversationLevel,
  togglePermission,
} from '../roleOptions';

const ALL = [
  ...CONVERSATION_LEVELS,
  ...ACTION_GROUPS.flatMap(group => group.actions),
];

describe('roleOptions', () => {
  it('has a text for each permission and template, in both languages', () => {
    [en.CUSTOM_ROLE, ptBR.CUSTOM_ROLE].forEach(texts => {
      const keys = ALL.map(permission => permission.toUpperCase()).sort();
      expect(Object.keys(texts.PERMISSIONS).sort()).toEqual(keys);
      expect(Object.keys(texts.HINTS).sort()).toEqual(keys);
      ROLE_TEMPLATES.forEach(({ key }) =>
        expect(texts.TEMPLATES[key].NAME).toBeTruthy()
      );
    });
  });

  it('starts each template with one conversation level and known permissions', () => {
    ROLE_TEMPLATES.forEach(({ permissions }) => {
      expect(
        permissions.filter(item => CONVERSATION_LEVELS.includes(item))
      ).toHaveLength(1);
      expect(ALL).toEqual(expect.arrayContaining(permissions));
      // Nothing that needs an area without it.
      expect(togglePermission(togglePermission(permissions, 'x'), 'x')).toEqual(
        permissions
      );
    });
  });

  it('keeps one conversation level at a time', () => {
    expect(
      setConversationLevel(
        ['conversation_manage', 'contact_view'],
        'conversation_unassigned_manage'
      )
    ).toEqual(['conversation_unassigned_manage', 'contact_view']);
  });

  it('drops what needs an area when the area goes', () => {
    expect(
      togglePermission(
        ['contact_view', 'contact_edit', 'contact_export'],
        'contact_view'
      )
    ).toEqual(['contact_edit']);
    expect(
      togglePermission(['crm_view', 'crm_edit', 'report_manage'], 'crm_view')
    ).toEqual(['report_manage']);
  });

  it('drops campaigns without the contact list and automations without all conversations', () => {
    expect(
      togglePermission(
        ['contact_view', 'campaign_manage', 'template_manage'],
        'contact_view'
      )
    ).toEqual(['template_manage']);
    expect(
      setConversationLevel(
        ['conversation_manage', 'automation_manage', 'label_manage'],
        'conversation_participating_manage'
      )
    ).toEqual(['conversation_participating_manage', 'label_manage']);
  });

  it('keeps the new areas out of the fixed templates', () => {
    const managed = ACTION_GROUPS.filter(({ key }) =>
      ['CAMPAIGNS', 'SOCIAL', 'KNOWLEDGE', 'AI', 'SETTINGS'].includes(key)
    ).flatMap(group => group.actions);
    expect(managed).toHaveLength(9);
    ROLE_TEMPLATES.forEach(({ permissions }) =>
      expect(permissions.filter(item => managed.includes(item))).toEqual([])
    );
  });
});

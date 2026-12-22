import {
  NAV_HUBS,
  NAV_HUB_ITEMS,
  hubRouteNames,
  hubSections,
  isNavHub,
} from '../navigationHubs';
import en from '../../i18n/locale/en/navHub.json';
import ptBR from '../../i18n/locale/pt_BR/navHub.json';

describe('navigationHubs', () => {
  it('only accepts the known hubs', () => {
    expect(NAV_HUBS).toEqual(['service', 'crm', 'ai', 'analysis', 'settings']);
    expect(isNavHub('crm')).toBe(true);
    expect(isNavHub('service')).toBe(true);
    expect(isNavHub('billing')).toBe(false);
    expect(isNavHub(undefined)).toBe(false);
  });

  it('gives every hub at least one section', () => {
    NAV_HUBS.forEach(hub => {
      expect(hubSections(hub).length).toBeGreaterThan(0);
    });
  });

  it('keeps sections in order of first appearance', () => {
    expect(hubSections('service').map(s => s.section)).toEqual([
      'SERVICE_DAY',
      'SERVICE_SETUP',
    ]);
    expect(hubSections('crm').map(s => s.section)).toEqual([
      'SALES_DAY',
      'SALES_PREP',
    ]);
    expect(hubSections('ai').map(s => s.section)).toEqual([
      'AI_TEAM',
      'AI_BUILD',
      'AI_WATCH',
    ]);
    expect(hubSections('settings').map(s => s.section)).toEqual([
      'YOUR_ACCOUNT',
      'YOUR_COMPANY',
      'INTEGRATIONS',
      'PRIVACY',
    ]);
  });

  it('drops cards the user cannot open and the sections left empty', () => {
    const sections = hubSections('analysis', item => item.key !== 'AUDIT_LOGS');
    expect(sections.map(s => s.section)).toEqual(['PERIOD_NUMBERS']);
    expect(sections[0].items.map(i => i.key)).not.toContain('AUDIT_LOGS');
  });

  it('never repeats a card inside the same hub', () => {
    NAV_HUBS.forEach(hub => {
      const ids = NAV_HUB_ITEMS.filter(i => i.hub === hub).map(
        i => `${i.route || i.href}:${JSON.stringify(i.query || {})}`
      );
      expect(new Set(ids).size).toBe(ids.length);
    });
  });

  it('keeps in the settings hub only what has no other menu', () => {
    expect(
      hubSections('settings').map(({ section, items }) => [
        section,
        items.map(i => i.key),
      ])
    ).toEqual([
      ['YOUR_ACCOUNT', ['PROFILE']],
      ['YOUR_COMPANY', ['ACCOUNT', 'AGENTS', 'ROLES', 'TEAMS']],
      ['INTEGRATIONS', ['WEBHOOKS', 'INTEGRATIONS', 'API_REFERENCE']],
      ['PRIVACY', ['PRIVACY']],
    ]);
  });

  it('prepares the sale with Meta and Google Ads, next to the lead rules', () => {
    const prep = hubSections('crm').find(s => s.section === 'SALES_PREP');
    const keys = prep.items.map(i => i.key);
    expect(keys.indexOf('META_CAPI')).toBe(keys.indexOf('LEAD_RULES') + 1);
    expect(keys.indexOf('GOOGLE_ADS')).toBe(keys.indexOf('META_CAPI') + 1);
  });

  it('lists the routes of a hub, with their detail pages', () => {
    // The alerts and their cases live in Atendimento now, out of the AI hub.
    expect(hubRouteNames('ai')).not.toContain('crm_alerts');
    expect(hubRouteNames('ai')).not.toContain('crm_alert_case');
    expect(hubRouteNames('analysis')).toContain('agent_reports_show');
    expect(hubRouteNames('ai')).not.toContain('crm_cases');
    expect(hubRouteNames('ai')).not.toContain('crm_funnels');
    expect(hubRouteNames('settings')).toContain('settings_teams_edit');
    expect(hubRouteNames('settings')).toContain(
      'settings_integrations_webhook'
    );
    expect(hubRouteNames('crm')).toContain('meta_capi_settings');
    expect(hubRouteNames('crm')).toContain('google_ads_settings');
  });

  it('keeps Integrations lit on the Serper.dev, contact lookup and weather pages', () => {
    const integrations = NAV_HUB_ITEMS.find(
      item => item.key === 'INTEGRATIONS'
    );
    [
      'settings_integrations_serper',
      'settings_integrations_external_contact_lookup',
      'settings_integrations_weather_forecast',
    ].forEach(route => {
      expect(integrations.activeOn).toContain(route);
      expect(hubRouteNames('settings')).toContain(route);
    });
  });

  it('lists the follow-ups in the CRM hub, next to the reminders', () => {
    const [day, prep] = hubSections('crm');
    const dayKeys = day.items.map(i => i.key);
    expect(dayKeys.indexOf('FOLLOWUP_QUEUE')).toBe(
      dayKeys.indexOf('REMINDERS') + 1
    );
    expect(prep.items.map(i => i.key)).toContain('FOLLOWUPS');
    const aiKeys = NAV_HUB_ITEMS.filter(i => i.hub === 'ai').map(i => i.key);
    expect(aiKeys).not.toContain('FOLLOWUPS');
    expect(aiKeys).not.toContain('FOLLOWUP_QUEUE');
    expect(hubRouteNames('crm')).toContain('crm_followups');
    expect(hubRouteNames('crm')).toContain('crm_followup_queue');
    expect(hubRouteNames('ai')).not.toContain('crm_followup_queue');
  });

  it('lists the daily screens and the settings of the service', () => {
    const [day, setup] = hubSections('service');
    expect(day.items.map(i => i.key)).toEqual([
      'CONVERSATIONS',
      'ATTENDANCE',
      'CALL_LOG',
      'WEBMAIL',
      'DIALER',
    ]);
    // A window, not a page.
    expect(day.items.filter(i => i.opensDialer).map(i => i.key)).toEqual([
      'DIALER',
    ]);
    expect(setup.items.map(i => i.key)).toEqual([
      'CANNED_RESPONSES',
      'MACROS',
      'LABELS',
      'AUTOMATION',
      'CONVERSATION_WORKFLOW',
      'AGENT_ASSIGNMENT',
      'WHATSAPP_TEMPLATES',
      'CALL_MENUS',
    ]);
    const routes = hubRouteNames('service');
    // The call menus (URA) live here only: no sidebar item, no settings card.
    ['settings_call_menus', 'settings_call_menus_edit'].forEach(route => {
      expect(routes).toContain(route);
      expect(hubRouteNames('settings')).not.toContain(route);
    });
    ['macros_wrapper', 'macros_new', 'macros_edit', 'canned_list'].forEach(
      route => {
        expect(routes).toContain(route);
        expect(hubRouteNames('settings')).not.toContain(route);
      }
    );
  });

  it('lists the AI screens out of the sidebar on the AI hub', () => {
    const build = hubSections('ai').find(s => s.section === 'AI_BUILD');
    const watch = hubSections('ai').find(s => s.section === 'AI_WATCH');
    const buildKeys = build.items.map(i => i.key);
    expect(buildKeys).toEqual(
      expect.arrayContaining(['AI_TOOLS', 'AI_KNOWLEDGE', 'AI_SETTINGS'])
    );
    expect(buildKeys.indexOf('AI_SETTINGS')).toBe(
      buildKeys.indexOf('AI_KNOWLEDGE') + 1
    );
    expect(watch.items.map(i => i.key)).toContain('AI_ACTIVITY');
    // The AI hub owns their screens, forms and tabs included, so "Ver tudo
    // em IA" lights up on them.
    [
      'crm_ai_tools_index',
      'crm_ai_tools_new',
      'crm_ai_tools_edit',
      'crm_ai_knowledge',
      'crm_ai_memory',
      'crm_ai_activity',
      'crm_ai_runs',
      'crm_ai_usage',
      'crm_ai_audit',
      'crm_ai_audit_conversations',
      'crm_ai_history',
      'settings_ai',
    ].forEach(route => expect(hubRouteNames('ai')).toContain(route));
    expect(hubRouteNames('settings')).not.toContain('settings_ai');
  });

  it('gives a screen listed in two hubs to the first hub only', () => {
    expect(hubRouteNames('service')).toContain('labels_list');
    expect(hubRouteNames('crm')).not.toContain('labels_list');
    expect(hubRouteNames('settings')).not.toContain('labels_list');
    expect(hubRouteNames('analysis')).toContain('auditlogs_list');
    expect(hubRouteNames('settings')).not.toContain('auditlogs_list');
    const all = NAV_HUBS.flatMap(hubRouteNames);
    expect(new Set(all).size).toBe(all.length);
  });

  it.each([
    ['en', en],
    ['pt_BR', ptBR],
  ])('has %s texts for every hub, section and card', (_locale, file) => {
    const { NAV_HUB: texts } = file;
    NAV_HUBS.forEach(hub => {
      const hubTexts = texts[hub.toUpperCase()];
      expect(hubTexts.TITLE).toBeTruthy();
      expect(hubTexts.DESCRIPTION).toBeTruthy();
      expect(hubTexts.SEE_ALL).toBeTruthy();
    });
    NAV_HUB_ITEMS.forEach(item => {
      expect(texts.SECTIONS[item.section]).toBeTruthy();
      expect(texts.ITEMS[item.key].TITLE).toBeTruthy();
      expect(texts.ITEMS[item.key].DESCRIPTION).toBeTruthy();
    });
  });
});

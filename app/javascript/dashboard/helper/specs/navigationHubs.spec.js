import {
  NAV_HUBS,
  NAV_HUB_ITEMS,
  hubRouteNames,
  hubSections,
  isNavHub,
} from '../navigationHubs';
import { AUTOMATION_ROUTES } from '../../routes/dashboard/instagramComments/instagramComments.routes';
import en from '../../i18n/locale/en/navHub.json';
import ptBR from '../../i18n/locale/pt_BR/navHub.json';

describe('navigationHubs', () => {
  it('only accepts the known hubs', () => {
    expect(NAV_HUBS).toEqual([
      'service',
      'social',
      'crm',
      'marketing',
      'ai',
      'analysis',
      'settings',
    ]);
    expect(isNavHub('marketing')).toBe(true);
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
      'CHANNELS',
      'INTEGRATIONS',
      'PRIVACY',
    ]);
  });

  it('drops cards the user cannot open and the sections left empty', () => {
    const sections = hubSections(
      'analysis',
      item => !['RATINGS', 'ACTIVITY_LOG'].includes(item.key)
    );
    expect(sections.map(s => s.section)).toEqual(['PERIOD_NUMBERS']);
    expect(sections[0].items.map(i => i.key)).not.toContain('ACTIVITY_LOG');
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
      [
        'YOUR_COMPANY',
        ['ACCOUNT', 'AGENTS', 'ROLES', 'TEAMS', 'PAYMENT_REQUESTS'],
      ],
      ['CHANNELS', ['INBOXES', 'WHATSAPP_TEMPLATES', 'WHATSAPP_FLOWS']],
      ['INTEGRATIONS', ['WEBHOOKS', 'INTEGRATIONS', 'API_REFERENCE']],
      ['PRIVACY', ['PRIVACY']],
    ]);
  });

  it('gathers ads, Meta, Google Ads, campaigns and lead capture in Marketing', () => {
    expect(
      hubSections('marketing').map(({ section, items }) => [
        section,
        items.map(i => i.key),
      ])
    ).toEqual([
      ['MARKETING_ADS', ['ADS', 'META_CAPI', 'GOOGLE_ADS']],
      [
        'MARKETING_CAMPAIGNS',
        ['CAMPAIGNS', 'CAMPAIGNS_LIVE_CHAT', 'CAMPAIGNS_SMS', 'CRM_CAMPAIGNS'],
      ],
      ['MARKETING_CAPTURE', ['LEAD_SOURCES', 'HELP_CENTER']],
    ]);
    // Out of the CRM hub, which keeps the sale (the lead sources stay next to
    // the lead rules, like in the Leads menu).
    const crm = NAV_HUB_ITEMS.filter(i => i.hub === 'crm').map(i => i.key);
    ['ADS', 'META_CAPI', 'GOOGLE_ADS', 'CAMPAIGNS', 'CRM_CAMPAIGNS'].forEach(
      key => expect(crm).not.toContain(key)
    );
    expect(crm).toContain('LEAD_SOURCES');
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
    expect(hubRouteNames('marketing')).toEqual(
      expect.arrayContaining([
        'meta_capi_settings',
        'google_ads_settings',
        'crm_ad',
        'campaigns_whatsapp_analytics',
        'portals_index',
      ])
    );
    // Connections, templates and flows: set up once, in the settings.
    ['settings_inbox_list', 'settings_inbox_show', 'settings_templates']
      .concat(['settings_whatsapp_flows'])
      .forEach(route => {
        expect(hubRouteNames('settings')).toContain(route);
        expect(hubRouteNames('service')).not.toContain(route);
        expect(hubRouteNames('marketing')).not.toContain(route);
      });
    // Listed in two hubs, lit by the first one only.
    expect(hubRouteNames('marketing')).not.toContain('crm_lead_sources');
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

  it('keeps the social networks in their own hub, out of the service', () => {
    expect(
      hubSections('social').map(({ section, items }) => [
        section,
        items.map(i => i.key),
      ])
    ).toEqual([
      ['SOCIAL_DAY', ['SOCIAL_POSTS', 'SOCIAL_STORIES', 'INSTAGRAM_COMMENTS']],
      ['SOCIAL_SETUP', ['COMMENT_AUTOMATIONS', 'SOCIAL_LIBRARY']],
      [
        'GOOGLE_BUSINESS',
        [
          'GOOGLE_REVIEWS',
          'GOOGLE_POSTS',
          'GOOGLE_NUMBERS',
          'GOOGLE_PROFILE',
          'GOOGLE_PHOTOS',
        ],
      ],
    ]);
    // Each card waits for the inbox or the profile it needs.
    const items = NAV_HUB_ITEMS.filter(i => i.hub === 'social');
    items.forEach(({ section, needsSocialInbox, needsGoogleProfile }) => {
      expect(Boolean(needsGoogleProfile)).toBe(section === 'GOOGLE_BUSINESS');
      expect(Boolean(needsSocialInbox)).toBe(section !== 'GOOGLE_BUSINESS');
    });
    const routes = hubRouteNames('social');
    expect(routes).toEqual(
      expect.arrayContaining([
        'social_posts',
        'social_stories',
        'social_story_rules_edit',
        'social_library',
        'instagram_comments',
        ...Object.values(AUTOMATION_ROUTES),
      ])
    );
    const service = hubRouteNames('service');
    routes.forEach(route => expect(service).not.toContain(route));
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
    expect(hubRouteNames('analysis')).toEqual(
      expect.arrayContaining(['activity_log_ratings', 'activity_log'])
    );
    expect(hubRouteNames('settings')).not.toContain('activity_log');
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

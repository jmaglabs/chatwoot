import { ACCOUNT_MODULE_FLAGS, FEATURE_FLAGS } from 'dashboard/featureFlags';
import {
  isAccountModuleFlag,
  isAccountModuleOff,
  unavailableRouteModule,
} from '../accountModules';
import { routes as aiAgentRoutes } from '../../routes/dashboard/crm/aiAgents/aiAgents.routes';
import { routes as alertRoutes } from '../../routes/dashboard/crm/alerts/alerts.routes';
import { routes as aiEvolutionRoutes } from '../../routes/dashboard/crm/aiEvolution/aiEvolution.routes';
import { routes as activityRoutes } from '../../routes/dashboard/crm/activity/activity.routes';
import { routes as followupRoutes } from '../../routes/dashboard/crm/followups/followup.routes';
import { routes as funnelRoutes } from '../../routes/dashboard/crm/funnels/funnel.routes';
import { routes as supportCaseRoutes } from '../../routes/dashboard/crm/supportCaseRoutes';
import en from '../../i18n/locale/en/accountModules.json';
import ptBR from '../../i18n/locale/pt_BR/accountModules.json';

const account = features => ({ id: 1, features });

describe('accountModules', () => {
  it('knows the module flags of features.yml', () => {
    expect(ACCOUNT_MODULE_FLAGS).toEqual([
      'agent_bots',
      'ai_agents',
      'crm_funnels',
      'crm_leads',
      'crm_ads',
      'whatsapp_calls',
      'whatsapp_flows',
      'conversation_pdf_export',
      'support_cases',
      'crm_followups',
      'new_reports',
      'meta_capi',
    ]);
    expect(isAccountModuleFlag(FEATURE_FLAGS.CRM_ADS)).toBe(true);
    expect(isAccountModuleFlag(FEATURE_FLAGS.HELP_CENTER)).toBe(false);
  });

  it('names every module in English and Portuguese', () => {
    ACCOUNT_MODULE_FLAGS.forEach(flag => {
      expect(en.ACCOUNT_MODULES.NAMES[flag]).toBeTruthy();
      expect(ptBR.ACCOUNT_MODULES.NAMES[flag]).toBeTruthy();
    });
  });

  it('is off only for a loaded account without the module', () => {
    const loaded = account({ crm_ads: true });
    expect(isAccountModuleOff(loaded, FEATURE_FLAGS.CRM_ADS)).toBe(false);
    expect(isAccountModuleOff(loaded, FEATURE_FLAGS.SUPPORT_CASES)).toBe(true);
    // Not a module: other rules decide.
    expect(isAccountModuleOff(loaded, FEATURE_FLAGS.HELP_CENTER)).toBe(false);
    expect(isAccountModuleOff(loaded, '')).toBe(false);
    // Still loading: nothing disappears.
    expect(isAccountModuleOff(undefined, FEATURE_FLAGS.CRM_ADS)).toBe(false);
    expect(isAccountModuleOff({}, FEATURE_FLAGS.CRM_ADS)).toBe(false);
  });

  it('finds the deepest matched route whose module is off', () => {
    const matched = [
      { meta: {} },
      { meta: { featureFlag: FEATURE_FLAGS.CRM_FUNNELS } },
      { meta: { featureFlag: FEATURE_FLAGS.CRM_LEADS } },
    ];
    expect(
      unavailableRouteModule(account({ crm_funnels: true }), matched)
    ).toBe('crm_leads');
    expect(
      unavailableRouteModule(
        account({ crm_funnels: true, crm_leads: true }),
        matched
      )
    ).toBeNull();
    expect(unavailableRouteModule(account({}), [])).toBeNull();
  });

  it.each([
    ['AI agents', aiAgentRoutes, FEATURE_FLAGS.AI_AGENTS],
    ['alerts', alertRoutes, FEATURE_FLAGS.AI_AGENTS],
    ['AI evolution', aiEvolutionRoutes, FEATURE_FLAGS.AI_AGENTS],
    ['activity', activityRoutes, FEATURE_FLAGS.CRM_FUNNELS],
    ['follow-ups', followupRoutes, FEATURE_FLAGS.CRM_FOLLOWUPS],
    ['cases', supportCaseRoutes, FEATURE_FLAGS.SUPPORT_CASES],
  ])('gates every %s route with its module', (_name, routes, flag) => {
    // Old addresses kept as bare redirects have no meta of their own.
    const pages = routes.filter(route => !route.redirect);
    expect(pages.length).toBeGreaterThan(0);
    pages.forEach(route => expect(route.meta.featureFlag).toBe(flag));
  });

  it('gates lead sources and rules with Leads and the rest of funnels with Funnels', () => {
    // The legacy crm/kanban entry is a bare redirect and has no meta.
    const pages = funnelRoutes.filter(route => !route.redirect);
    expect(pages.length).toBeGreaterThan(0);
    pages.forEach(route => {
      const isLead = /lead-(sources|rules)/.test(route.path);
      expect(route.meta.featureFlag).toBe(
        isLead ? FEATURE_FLAGS.CRM_LEADS : FEATURE_FLAGS.CRM_FUNNELS
      );
    });
  });
});

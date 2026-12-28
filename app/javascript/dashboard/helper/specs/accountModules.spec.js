import { ACCOUNT_MODULE_FLAGS, FEATURE_FLAGS } from 'dashboard/featureFlags';
import {
  inboxChannelModule,
  isAccountModuleFlag,
  isAccountModuleOff,
  isChannelCardOn,
  offInboxChannelModule,
  unavailableRouteModule,
  whatsappProviderModule,
} from '../accountModules';
import featureList from '../../../../../config/features.yml';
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
    const moduleNames = featureList
      .filter(feature => feature.module)
      .map(feature => feature.name);
    expect([...ACCOUNT_MODULE_FLAGS].sort()).toEqual([...moduleNames].sort());
    expect(ACCOUNT_MODULE_FLAGS).toHaveLength(40);
    expect(isAccountModuleFlag(FEATURE_FLAGS.CRM_ADS)).toBe(true);
    expect(isAccountModuleFlag(FEATURE_FLAGS.HELP_CENTER)).toBe(true);
    expect(isAccountModuleFlag(FEATURE_FLAGS.CHANNEL_WHATSAPP_WAHA)).toBe(true);
    expect(isAccountModuleFlag(FEATURE_FLAGS.LABELS)).toBe(false);
    expect(isAccountModuleFlag(FEATURE_FLAGS.AUDIT_LOGS)).toBe(false);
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
    expect(isAccountModuleOff(loaded, FEATURE_FLAGS.LABELS)).toBe(false);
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

    // A page of several modules is off only when all of them are.
    const comments = [
      { meta: { featureFlag: ['channel_instagram', 'channel_facebook'] } },
    ];
    expect(unavailableRouteModule(account({}), comments)).toBe(
      'channel_instagram'
    );
    expect(
      unavailableRouteModule(account({ channel_facebook: true }), comments)
    ).toBeNull();
  });

  it.each([
    ['AI agents', aiAgentRoutes, FEATURE_FLAGS.AI_AGENTS],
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

  it('keeps the old alerts address only as a redirect to Atendimento', () => {
    expect(alertRoutes.length).toBeGreaterThan(0);
    alertRoutes.forEach(route => expect(route.redirect).toBeDefined());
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

  describe('account resources', () => {
    const allOn = account(
      Object.fromEntries(ACCOUNT_MODULE_FLAGS.map(flag => [flag, true]))
    );
    const without = (...flags) =>
      account(
        Object.fromEntries(
          ACCOUNT_MODULE_FLAGS.filter(flag => !flags.includes(flag)).map(
            flag => [flag, true]
          )
        )
      );

    it('hides a channel card only when every resource behind it is off', () => {
      expect(isChannelCardOn(allOn, 'telegram')).toBe(true);
      expect(isChannelCardOn(without('channel_telegram'), 'telegram')).toBe(
        false
      );
      // WhatsApp stays while one provider is still on.
      expect(
        isChannelCardOn(
          without(
            'channel_whatsapp_cloud',
            'channel_whatsapp_embedded',
            'channel_twilio'
          ),
          'whatsapp'
        )
      ).toBe(true);
      expect(
        isChannelCardOn(
          without(
            'channel_whatsapp_cloud',
            'channel_whatsapp_embedded',
            'channel_whatsapp_waha',
            'channel_twilio'
          ),
          'whatsapp'
        )
      ).toBe(false);
      // SMS goes through Bandwidth or Twilio.
      expect(isChannelCardOn(without('channel_sms'), 'sms')).toBe(true);
      expect(
        isChannelCardOn(without('channel_sms', 'channel_twilio'), 'sms')
      ).toBe(false);
      // Unknown cards and a loading account keep showing.
      expect(isChannelCardOn(without('channel_api'), 'voice')).toBe(true);
      expect(isChannelCardOn({}, 'api')).toBe(true);
    });

    it.each([
      ['whatsapp', 'channel_whatsapp_embedded'],
      ['whatsapp_manual', 'channel_whatsapp_cloud'],
      ['360dialog', 'channel_whatsapp_cloud'],
      ['twilio', 'channel_twilio'],
      ['waha', 'channel_whatsapp_waha'],
      ['unofficial', 'channel_whatsapp_waha'],
      [undefined, 'channel_whatsapp_cloud'],
    ])('maps the WhatsApp provider %s to %s', (provider, flag) => {
      expect(whatsappProviderModule(provider)).toBe(flag);
    });

    it.each([
      [{ channel_type: 'Channel::WebWidget' }, 'channel_website'],
      [{ channel_type: 'Channel::Api' }, 'channel_api'],
      [{ channel_type: 'Channel::Telegram' }, 'channel_telegram'],
      [{ channel_type: 'Channel::Line' }, 'channel_line'],
      [{ channel_type: 'Channel::Sms' }, 'channel_sms'],
      [{ channel_type: 'Channel::TwilioSms' }, 'channel_twilio'],
      [{ channel_type: 'Channel::Email' }, 'channel_email'],
      [
        { channel_type: 'Channel::Whatsapp', provider: 'waha' },
        'channel_whatsapp_waha',
      ],
      [
        {
          channel_type: 'Channel::Whatsapp',
          provider: 'whatsapp_cloud',
          provider_config: { source: 'embedded_signup' },
        },
        'channel_whatsapp_embedded',
      ],
      [
        { channel_type: 'Channel::Whatsapp', provider: 'whatsapp_cloud' },
        'channel_whatsapp_cloud',
      ],
    ])('knows the resource of the inbox %o', (inbox, flag) => {
      expect(inboxChannelModule(inbox)).toBe(flag);
    });

    it('warns only for an inbox whose channel resource is off', () => {
      const inbox = { channel_type: 'Channel::Telegram' };
      expect(offInboxChannelModule(allOn, inbox)).toBeNull();
      expect(offInboxChannelModule(without('channel_telegram'), inbox)).toBe(
        'channel_telegram'
      );
      expect(offInboxChannelModule({}, inbox)).toBeNull();
      expect(offInboxChannelModule(allOn, undefined)).toBeNull();
    });
  });
});

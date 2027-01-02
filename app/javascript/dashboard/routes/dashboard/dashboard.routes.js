import settings from './settings/settings.routes';
import conversation from './conversation/conversation.routes';
import { routes as searchRoutes } from '../../modules/search/search.routes';
import { routes as contactRoutes } from './contacts/routes';
import { routes as companyRoutes } from './companies/routes';
import { routes as inboxRoutes } from './inbox/routes';
import { routes as webmailRoutes } from './webmail/webmail.routes';
import { frontendURL } from '../../helper/URLHelper';
import {
  SYSTEM_CHOOSER_PATH,
  SYSTEM_CHOOSER_ROUTE,
} from '../../helper/systems';
import { FEATURE_FLAGS } from '../../featureFlags';
import helpcenterRoutes from './helpcenter/helpcenter.routes';
import campaignsRoutes from './campaigns/campaigns.routes';
import { routes as copilotRoutes } from './copilot/routes';
import AppContainer from './Dashboard.vue';
import Suspended from './suspended/Index.vue';
import NoAccounts from './noAccounts/Index.vue';
import ShopifySelectAccount from './shopify/SelectAccount.vue';
import OnboardingAccountDetails from './onboarding/Index.vue';
import OnboardingInboxSetup from './onboarding/InboxSetup.vue';
import SystemChooser from './systems/SystemChooser.vue';
import { routes as supportCaseRoutes } from './crm/supportCaseRoutes';
import { routes as funnelRoutes } from './crm/funnels/funnel.routes';
import { routes as aiAgentRoutes } from './crm/aiAgents/aiAgents.routes';
import { routes as aiTeamRoutes } from './crm/aiTeam/aiTeam.routes';
import { routes as crmAlertRoutes } from './crm/alerts/alerts.routes';
import { routes as crmAttendanceRoutes } from './crm/attendance/attendance.routes';
import { routes as activityLogRoutes } from './activityLog/activityLog.routes';
import { routes as crmGoalsRoutes } from './crm/goals/goals.routes';
import { routes as crmAiEvolutionRoutes } from './crm/aiEvolution/aiEvolution.routes';
import { routes as followupRoutes } from './crm/followups/followup.routes';
import { routes as chatbotRoutes } from './crm/chatbots/chatbots.routes';
import { routes as crmCampaignRoutes } from './crm/campaigns/campaigns.routes';
import { routes as dialerRoutes } from './dialer/dialer.routes';
import { routes as callLogRoutes } from './callLog/callLog.routes';
import { routes as socialRoutes } from './social/social.routes';
import { routes as googleBusinessRoutes } from './googleBusiness/googleBusiness.routes';
import { routes as instagramCommentRoutes } from './instagramComments/instagramComments.routes';
import { routes as needsYouRoutes } from './needsYou/needsYou.routes';
import { routes as shortLinkRoutes } from './shortLinks/shortLinks.routes';

export default {
  routes: [
    {
      path: frontendURL('shopify/select-account'),
      name: 'shopify_select_account',
      component: ShopifySelectAccount,
    },
    {
      path: frontendURL('accounts/:accountId'),
      component: AppContainer,
      children: [
        ...copilotRoutes,
        ...inboxRoutes,
        ...webmailRoutes,
        ...conversation.routes,
        ...settings.routes,
        ...contactRoutes,
        ...companyRoutes,
        ...searchRoutes,
        ...helpcenterRoutes.routes,
        ...campaignsRoutes.routes,
        ...supportCaseRoutes,
        ...funnelRoutes,
        ...aiAgentRoutes,
        ...aiTeamRoutes,
        ...crmAlertRoutes,
        ...crmAttendanceRoutes,
        ...activityLogRoutes,
        ...needsYouRoutes,
        ...shortLinkRoutes,
        ...crmGoalsRoutes,
        ...crmAiEvolutionRoutes,
        ...followupRoutes,
        ...chatbotRoutes,
        ...crmCampaignRoutes,
        ...dialerRoutes,
        ...callLogRoutes,
        ...instagramCommentRoutes,
        ...googleBusinessRoutes,
        ...socialRoutes,
        {
          path: 'crm/ads',
          name: 'crm_ads',
          meta: {
            permissions: ['administrator'],
            featureFlag: FEATURE_FLAGS.CRM_ADS,
          },
          component: () => import('./crm/ads/CrmAds.vue'),
        },
        {
          path: 'crm/ads/:adId(\\d+)',
          name: 'crm_ad',
          meta: {
            permissions: ['administrator'],
            featureFlag: FEATURE_FLAGS.CRM_ADS,
          },
          component: () => import('./crm/ads/CrmAdDetail.vue'),
        },
        {
          path: 'crm/reminders',
          name: 'crm_reminders',
          meta: { permissions: ['administrator', 'agent', 'custom_role'] },
          component: () => import('./crm/CrmReminders.vue'),
        },
        {
          // "See all in ..." page of a sidebar group. Each card still obeys
          // the permissions of its own route.
          path: 'hub/:hub(service|social|crm|marketing|ai|analysis|settings)',
          name: 'nav_hub',
          meta: { permissions: ['administrator', 'agent', 'custom_role'] },
          component: () => import('./navHub/NavHub.vue'),
        },
      ],
    },
    {
      path: frontendURL('accounts/:accountId/onboarding'),
      name: 'onboarding_account_details',
      meta: {
        permissions: ['administrator', 'agent', 'custom_role'],
      },
      component: OnboardingAccountDetails,
    },
    {
      path: frontendURL('accounts/:accountId/onboarding/inbox-setup'),
      name: 'onboarding_inbox_setup',
      meta: {
        permissions: ['administrator', 'agent', 'custom_role'],
      },
      component: OnboardingInboxSetup,
    },
    {
      // Which system to open, asked after every login. Outside the container:
      // no menu of any system yet.
      path: frontendURL(`accounts/:accountId/${SYSTEM_CHOOSER_PATH}`),
      name: SYSTEM_CHOOSER_ROUTE,
      meta: {
        permissions: ['administrator', 'agent', 'custom_role'],
      },
      component: SystemChooser,
    },
    {
      path: frontendURL('accounts/:accountId/suspended'),
      name: 'account_suspended',
      meta: {
        permissions: ['administrator', 'agent', 'custom_role'],
      },
      component: Suspended,
    },
    {
      path: frontendURL('no-accounts'),
      name: 'no_accounts',
      component: NoAccounts,
    },
  ],
};

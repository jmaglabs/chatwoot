import { EVERYONE } from 'dashboard/constants/permissions';
import { SYSTEMS } from 'dashboard/helper/systems';

export const SHORT_LINK_ROUTES = {
  LIST: 'short_links',
  REPORT: 'short_links_report',
  CAMPAIGNS: 'short_links_campaigns',
};

// The screens of the Short links system: for whoever an administrator gave it
// to, in an installation that has an address for the links.
const ACCESS = { system: SYSTEMS.LINKS, permissions: EVERYONE };

export const routes = [
  {
    path: 'short-links',
    name: SHORT_LINK_ROUTES.LIST,
    meta: ACCESS,
    component: () => import('./pages/ShortLinksPage.vue'),
  },
  {
    path: 'short-links/report',
    name: SHORT_LINK_ROUTES.REPORT,
    meta: ACCESS,
    component: () => import('./pages/ShortLinksReportPage.vue'),
  },
  {
    path: 'short-links/campaigns',
    name: SHORT_LINK_ROUTES.CAMPAIGNS,
    meta: ACCESS,
    component: () => import('./pages/ShortLinksCampaignsPage.vue'),
  },
];

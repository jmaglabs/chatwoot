import { frontendURL } from '../../../helper/URLHelper';
import BlacklistIndex from './pages/BlacklistIndex.vue';
import CompanySearchIndex from './pages/CompanySearchIndex.vue';
import ContactsIndex from './pages/ContactsIndex.vue';
import LeadsIndex from './pages/LeadsIndex.vue';
import ContactManageView from './pages/ContactManageView.vue';
import { FEATURE_FLAGS } from '../../../featureFlags';

const commonMeta = {
  featureFlag: FEATURE_FLAGS.CRM,
  permissions: ['administrator', 'agent', 'contact_view'],
};

export const routes = [
  {
    path: frontendURL('accounts/:accountId/contacts'),
    component: ContactsIndex,
    meta: commonMeta,
    children: [
      {
        path: '',
        name: 'contacts_dashboard_index',
        component: ContactsIndex,
        meta: commonMeta,
      },
      {
        path: 'segments/:segmentId',
        name: 'contacts_dashboard_segments_index',
        component: ContactsIndex,
        meta: commonMeta,
      },
      {
        path: 'labels/:label',
        name: 'contacts_dashboard_labels_index',
        component: ContactsIndex,
        meta: commonMeta,
      },
      {
        // Quick filter of the list: the contacts the AI never answers.
        path: 'ai-blocked',
        name: 'contacts_dashboard_ai_blocked',
        component: ContactsIndex,
        meta: commonMeta,
      },
      {
        path: 'active',
        name: 'contacts_dashboard_active',
        // Old page, now a quick filter of the list.
        redirect: ({ params }) => ({
          name: 'contacts_dashboard_index',
          params,
          query: { situation: 'online' },
        }),
      },
    ],
  },
  {
    path: frontendURL('accounts/:accountId/leads'),
    name: 'leads_dashboard_index',
    component: LeadsIndex,
    meta: { ...commonMeta, featureFlag: FEATURE_FLAGS.CRM_LEADS },
  },
  {
    // Search companies on Google Maps (Serper.dev) and turn them into leads.
    path: frontendURL('accounts/:accountId/leads/company-search'),
    name: 'leads_company_search',
    component: CompanySearchIndex,
    meta: { ...commonMeta, featureFlag: FEATURE_FLAGS.CRM_LEADS },
  },
  {
    // Before the page of one contact, or "blacklist" would be read as its id.
    path: frontendURL('accounts/:accountId/contacts/blacklist'),
    name: 'contacts_blacklist_index',
    component: BlacklistIndex,
    meta: commonMeta,
  },
  {
    path: frontendURL('accounts/:accountId/contacts/:contactId'),
    component: ContactManageView,
    meta: commonMeta,
    children: [
      {
        path: '',
        name: 'contacts_edit',
        component: ContactManageView,
        meta: commonMeta,
      },
      {
        path: 'segments/:segmentId',
        name: 'contacts_edit_segment',
        component: ContactManageView,
        meta: commonMeta,
      },
      {
        path: 'labels/:label',
        name: 'contacts_edit_label',
        component: ContactManageView,
        meta: commonMeta,
      },
    ],
  },
];

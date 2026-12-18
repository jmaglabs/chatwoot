import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import dashboard from '../../routes/dashboard/dashboard.routes';

// BackButton imports the router, which imports these routes back.
vi.mock('dashboard/routes/index', () => ({ default: {} }));

const flat = list =>
  list.flatMap(route => [route, ...flat(route.children || [])]);
const allRoutes = flat(dashboard.routes);
const byName = name => allRoutes.find(route => route.name === name);

// The sidebar, command bar and Dashboard.vue read meta.featureFlag, so these
// pages leave the menu and show "module unavailable" when the resource is off.
describe('account resource routes', () => {
  it.each([
    ['inbox_view', FEATURE_FLAGS.INBOX_HUB],
    ['settings_integrations_webhook', FEATURE_FLAGS.API_AND_WEBHOOKS],
    [
      'settings_integrations_external_contact_lookup',
      FEATURE_FLAGS.EXTERNAL_CONTACT_LOOKUP,
    ],
    ['settings_data_import_show', FEATURE_FLAGS.DATA_IMPORT],
  ])('gates %s with %s', (name, flag) => {
    expect(byName(name)?.meta?.featureFlag).toBe(flag);
  });

  it.each([
    ['webmail', FEATURE_FLAGS.WEBMAIL],
    ['crm/campaigns', FEATURE_FLAGS.CRM_CAMPAIGNS],
  ])('gates every %s page with its resource', (segment, flag) => {
    // "Abrir como conversa" (webmail_conversation) is a plain conversation
    // and keeps opening, like the inboxes of a channel that was turned off.
    const pages = allRoutes.filter(
      route =>
        route.path?.includes(segment) &&
        !route.redirect &&
        route.component &&
        route.name !== 'webmail_conversation'
    );
    expect(pages.length).toBeGreaterThan(0);
    pages.forEach(route => expect(route.meta?.featureFlag).toBe(flag));
  });
});

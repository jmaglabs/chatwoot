import { createMemoryHistory, createRouter } from 'vue-router';
import { unavailableRouteModule } from 'dashboard/helper/accountModules';
import { dialerRequest } from 'dashboard/composables/useTwilioDialer';
import { TWILIO_DIALER_ROUTE, routes } from '../dialer.routes';

describe('Discador route', () => {
  const moduleFor = features =>
    unavailableRouteModule({ id: 1, features }, routes);

  it('belongs to the Twilio resource of the account', () => {
    expect(moduleFor({ channel_twilio: true })).toBeNull();
    expect(moduleFor({ channel_twilio: false })).toBe('channel_twilio');
  });

  it('does not depend on the WhatsApp call resources', () => {
    expect(
      moduleFor({
        channel_twilio: true,
        whatsapp_calls: false,
        whatsapp_outbound_calls: false,
      })
    ).toBeNull();
  });

  it('is open to everyone of the account, custom roles too', () => {
    expect(routes[0].meta.permissions).toEqual([
      'administrator',
      'agent',
      'custom_role',
    ]);
  });

  it('leads a saved address to Ligações with the window open', async () => {
    const router = createRouter({
      history: createMemoryHistory(),
      routes: [
        {
          path: '/app/accounts/:accountId/calls',
          name: 'call_log',
          component: {},
        },
        ...routes.map(route => ({
          ...route,
          path: '/app/accounts/:accountId/dialer',
        })),
      ],
    });
    // The menu only asks who may see it: nothing opens.
    expect(
      router.resolve({ name: TWILIO_DIALER_ROUTE, params: { accountId: 7 } })
        .meta.featureFlag
    ).toBe('channel_twilio');
    expect(dialerRequest.value).toBeNull();

    await router.push('/app/accounts/7/dialer');
    expect(router.currentRoute.value.fullPath).toBe('/app/accounts/7/calls');
    expect(dialerRequest.value).toEqual({ inboxId: null, number: '' });
  });
});

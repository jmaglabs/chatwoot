import { mount, RouterLinkStub } from '@vue/test-utils';
import { ref } from 'vue';
import TemplateRequiredNotice from '../TemplateRequiredNotice.vue';

const { state } = vi.hoisted(() => ({ state: {} }));

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: key => key.split('.').pop() }),
}));
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: key =>
    ref(
      {
        'inboxes/getInbox': () => ({
          provider: state.provider,
          content_templates: { templates: state.twilioTemplates },
        }),
        'inboxes/getFilteredWhatsAppTemplates': () => state.templates,
        'inboxes/getUIFlags': { isFetching: state.isFetching },
      }[key]
    ),
}));
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ checkPermissions: () => state.isAdmin }),
}));

const mountNotice = (props = {}) =>
  mount(TemplateRequiredNotice, {
    props: { inboxId: 2, ...props },
    global: { stubs: { RouterLink: RouterLinkStub } },
  });

describe('TemplateRequiredNotice', () => {
  beforeEach(() => {
    Object.assign(state, {
      templates: [],
      twilioTemplates: [],
      provider: 'whatsapp_cloud',
      isFetching: false,
      isAdmin: true,
    });
  });

  it('asks to choose a template when there is one', () => {
    state.templates = [{ name: 'welcome' }];

    expect(mountNotice().text()).toBe('REQUIRED');
  });

  it('only counts approved Twilio templates', async () => {
    state.twilioTemplates = [{ status: 'pending' }];
    expect(mountNotice({ isTwilio: true }).text()).toContain('EMPTY');

    state.twilioTemplates = [{ status: 'approved' }];
    expect(mountNotice({ isTwilio: true }).text()).toBe('REQUIRED');
  });

  it('shows an administrator where to create and sync the first template', () => {
    const wrapper = mountNotice();

    expect(wrapper.text()).toContain('EMPTY');
    expect(wrapper.find('a[target="_blank"]').attributes('href')).toContain(
      'business.facebook.com'
    );
    expect(wrapper.findComponent(RouterLinkStub).props('to')).toEqual({
      name: 'settings_templates',
    });
  });

  it('follows the provider of the inbox', () => {
    expect(
      mountNotice({ isTwilio: true })
        .find('a[target="_blank"]')
        .attributes('href')
    ).toContain('console.twilio.com');

    state.provider = 'default';
    expect(mountNotice().find('a[target="_blank"]').exists()).toBe(false);
  });

  it('sends an agent to an administrator', () => {
    state.isAdmin = false;
    const wrapper = mountNotice();

    expect(wrapper.text()).toContain('ASK_ADMIN');
    expect(wrapper.findComponent(RouterLinkStub).exists()).toBe(false);
  });

  it('does not say there is none while the list loads', () => {
    state.isFetching = true;

    expect(mountNotice().text()).toBe('REQUIRED');
  });
});

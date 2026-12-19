import { ref } from 'vue';
import { shallowMount } from '@vue/test-utils';
import ContactManageView from '../ContactManageView.vue';

const dialog = vi.hoisted(() => ({ open: vi.fn(), close: vi.fn() }));
const router = vi.hoisted(() => ({ back: vi.fn(), push: vi.fn() }));

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch: vi.fn() }),
  useMapGetter: name =>
    name === 'contacts/getUIFlags'
      ? ref({})
      : ref(() => ({ id: 5, name: 'Contato fictício' })),
}));
vi.mock('vue-router', () => ({
  useRoute: () => ({ params: { accountId: 1, contactId: 5 } }),
  useRouter: () => router,
}));

const mountView = () =>
  shallowMount(ContactManageView, {
    global: {
      mocks: { $t: key => key },
      stubs: {
        ContactsDetailsLayout: {
          name: 'ContactsDetailsLayout',
          emits: ['merge', 'goToContactsList', 'toggleBlock'],
          template:
            '<div><slot /><slot name="sidebarHeader" /><slot name="sidebar" /></div>',
        },
        Dialog: {
          name: 'Dialog',
          methods: { open: dialog.open, close: dialog.close },
          template: '<div><slot /></div>',
        },
      },
    },
  });

describe('ContactManageView', () => {
  beforeEach(() => {
    dialog.open.mockClear();
    dialog.close.mockClear();
  });

  it('shows four tabs, without merge', () => {
    const tabs = mountView().findComponent({ name: 'TabBar' }).props('tabs');

    expect(tabs.map(tab => tab.value)).toEqual([
      'attributes',
      'history',
      'notes',
      'media',
    ]);
  });

  it('opens the merge dialog from the ⋯ menu', async () => {
    const wrapper = mountView();
    await wrapper
      .findComponent({ name: 'ContactsDetailsLayout' })
      .vm.$emit('merge');

    expect(dialog.open).toHaveBeenCalledTimes(1);
  });

  it('closes the dialog when the merge is cancelled', async () => {
    const wrapper = mountView();
    await wrapper.findComponent({ name: 'ContactMerge' }).vm.$emit('resetTab');

    expect(dialog.close).toHaveBeenCalledTimes(1);
  });

  it('closes the dialog and goes back after a merge', async () => {
    const wrapper = mountView();
    await wrapper
      .findComponent({ name: 'ContactMerge' })
      .vm.$emit('goToContactsList');

    expect(dialog.close).toHaveBeenCalledTimes(1);
    expect(router.back.mock.calls.length + router.push.mock.calls.length).toBe(
      1
    );
  });
});

import { h, onMounted, onUnmounted } from 'vue';
import { createMemoryHistory, createRouter } from 'vue-router';
import { createStore } from 'vuex';
import { flushPromises, mount } from '@vue/test-utils';
import Dashboard from '../Dashboard.vue';

vi.mock('dashboard/composables/useUISettings', async () => {
  const { ref: createRef } = await import('vue');
  return {
    useUISettings: () => ({
      uiSettings: createRef({}),
      updateUISettings: vi.fn(),
    }),
  };
});

vi.mock('dashboard/composables/useAccount', async () => {
  const { ref: createRef } = await import('vue');
  return { useAccount: () => ({ accountId: createRef(1) }) };
});

const RoutedContent = { template: '<div class="routed-content" />' };

const ROUTES = [
  { path: '/', name: 'home', component: RoutedContent },
  {
    path: '/app/accounts/:accountId/hub/:hub',
    name: 'nav_hub',
    component: RoutedContent,
  },
  {
    path: '/app/accounts/:accountId/social/posts',
    name: 'social_posts',
    meta: { system: 'social' },
    component: RoutedContent,
  },
  {
    path: '/app/accounts/:accountId/settings/general',
    name: 'general_settings_index',
    component: RoutedContent,
  },
];

// The person of the session, with the systems an administrator opened in the
// account of the address.
const buildStore = systems =>
  createStore({
    getters: {
      getCurrentUser: () => ({ id: 3, accounts: [{ id: 1, systems }] }),
      getCurrentAccountId: () => 1,
    },
  });

const ASSISTANTS = [
  'copilot-launcher-stub',
  'ai-team-launcher-stub',
  'copilot-container-stub',
];
const ATTENDANCE_WINDOWS = 'attendance-windows-stub';

// The command bar binds cmd+k / ctrl+k when it mounts and unbinds when it
// unmounts, so the hotkey only works while the component stays mounted.
const createCommandBarStub = tracker => ({
  name: 'CommandBar',
  setup() {
    tracker.mounts += 1;
    const onKeydown = event => {
      if (event.key === 'k' && (event.metaKey || event.ctrlKey)) {
        tracker.opens += 1;
      }
    };
    onMounted(() => document.addEventListener('keydown', onKeydown));
    onUnmounted(() => document.removeEventListener('keydown', onKeydown));
    return () => h('div', { class: 'command-bar' });
  },
});

const pressHotkey = (modifier = 'metaKey') =>
  document.dispatchEvent(
    new KeyboardEvent('keydown', { key: 'k', [modifier]: true })
  );

describe('Dashboard', () => {
  let wrapper;

  const mountDashboard = async ({
    systems = ['chat', 'social'],
    path = '/',
  } = {}) => {
    const commandBar = { mounts: 0, opens: 0 };
    const router = createRouter({
      history: createMemoryHistory(),
      routes: ROUTES,
    });
    await router.push(path);
    await router.isReady();

    wrapper = mount(Dashboard, {
      global: {
        plugins: [router, buildStore(systems)],
        stubs: {
          CommandBar: createCommandBarStub(commandBar),
          NextSidebar: true,
          AttendanceWindows: true,
          MobileSidebarLauncher: true,
          CopilotLauncher: true,
          AiTeamLauncher: true,
          CopilotContainer: true,
          AddAccountModal: true,
          WootKeyShortcutModal: true,
        },
      },
    });
    await flushPromises();

    return { commandBar };
  };

  const shown = names =>
    [].concat(names).filter(name => wrapper.find(name).exists());

  afterEach(() => {
    wrapper?.unmount();
    window.sessionStorage.clear();
  });

  it('renders the routed content without an upgrade page', async () => {
    await mountDashboard();

    expect(wrapper.find('.routed-content').exists()).toBe(true);
    expect(wrapper.find('.upgrade-page').exists()).toBe(false);
  });

  it('mounts the command bar once', async () => {
    const { commandBar } = await mountDashboard();

    expect(wrapper.find('.command-bar').exists()).toBe(true);
    expect(commandBar.mounts).toBe(1);
  });

  it.each(['metaKey', 'ctrlKey'])('opens on %s + k', async modifier => {
    const { commandBar } = await mountDashboard();

    pressHotkey(modifier);

    expect(commandBar.opens).toBe(1);
  });

  describe('what follows the system on the screen', () => {
    it('keeps the assistants and the windows of an attendance in the Chat system', async () => {
      await mountDashboard();

      expect(shown(ASSISTANTS)).toEqual(ASSISTANTS);
      expect(shown(ATTENDANCE_WINDOWS)).toEqual([ATTENDANCE_WINDOWS]);
    });

    it.each([
      ['the home', '/app/accounts/1/hub/social'],
      ['a screen', '/app/accounts/1/social/posts'],
    ])(
      'leaves the assistants out of %s of the Social media system',
      async (_title, path) => {
        await mountDashboard({ path });

        expect(shown(ASSISTANTS)).toEqual([]);
        // An attendance of this person may go on meanwhile in the Chat.
        expect(shown(ATTENDANCE_WINDOWS)).toEqual([ATTENDANCE_WINDOWS]);
      }
    );

    it('brings the assistants back on a hub of the Chat system', async () => {
      await mountDashboard({ path: '/app/accounts/1/hub/crm' });

      expect(shown(ASSISTANTS)).toEqual(ASSISTANTS);
    });

    it('opens no window of an attendance to who has no Chat', async () => {
      await mountDashboard({
        systems: ['social'],
        path: '/app/accounts/1/hub/social',
      });

      expect(shown([...ASSISTANTS, ATTENDANCE_WINDOWS])).toEqual([]);
    });

    it('follows the only system of the person on a screen of all systems', async () => {
      await mountDashboard({
        systems: ['social'],
        path: '/app/accounts/1/settings/general',
      });

      expect(shown([...ASSISTANTS, ATTENDANCE_WINDOWS])).toEqual([]);
    });

    it('keeps the system the person came from on a screen of all systems', async () => {
      window.sessionStorage.setItem('cw_system:1:3', 'social');
      await mountDashboard({ path: '/app/accounts/1/settings/general' });

      expect(shown(ASSISTANTS)).toEqual([]);
      expect(shown(ATTENDANCE_WINDOWS)).toEqual([ATTENDANCE_WINDOWS]);
    });

    it('keeps everything for a person with only the Chat', async () => {
      await mountDashboard({ systems: ['chat'] });

      expect(shown([...ASSISTANTS, ATTENDANCE_WINDOWS])).toEqual([
        ...ASSISTANTS,
        ATTENDANCE_WINDOWS,
      ]);
    });
  });
});

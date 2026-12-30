import { mount } from '@vue/test-utils';
import { nextTick, ref } from 'vue';
import { createMemoryHistory, createRouter } from 'vue-router';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useAreaNavigation } from '../useAreaNavigation';

vi.mock('dashboard/composables/usePolicy');

const NAMES = [
  'overview',
  'funnels',
  'contacts',
  'contact',
  'goals',
  'hub',
  'search',
];
const PATHS = { contact: '/contacts/:id' };
const entry = (name, extra = {}) => ({
  name,
  to: { name },
  activeOn: [name],
  ...extra,
});
const buildAreas = () => [
  {
    name: 'crm',
    items: [
      entry('funnels'),
      entry('contacts', { activeOn: ['contacts', 'contact'] }),
      entry('hub', { activeOn: ['goals'], isSeeAll: true }),
    ],
    tabs: [],
    cards: [entry('goals')],
  },
  {
    name: 'service',
    items: [
      {
        name: 'conversations',
        children: [
          entry('all'),
          { name: 'team', to: { name: 'team', params: { id: 5 } } },
        ],
      },
    ],
    tabs: [],
    cards: [],
  },
];

let blocked;
const start = async (path, { areas = ref(buildAreas()), key } = {}) => {
  usePolicy.mockReturnValue({
    shouldShow: (_, permissions) => !permissions.some(p => blocked.has(p)),
  });
  const router = createRouter({
    history: createMemoryHistory(),
    routes: [
      ...[...NAMES, 'all'].map(name => ({
        path: PATHS[name] || `/${name}`,
        name,
        meta: { permissions: [name] },
        component: { template: '<i />' },
      })),
      { path: '/team/:id', name: 'team', component: { template: '<i />' } },
    ],
  });
  await router.push(path);
  const storageKey = ref(key || '1:2');
  let navigation;
  mount(
    {
      setup() {
        navigation = useAreaNavigation({
          areas,
          fixedEntries: ref([entry('overview')]),
          storageKey,
        });
        return () => null;
      },
    },
    { global: { plugins: [router] } }
  );
  return { router, storageKey, areas, ...navigation };
};

describe('useAreaNavigation', () => {
  beforeEach(() => {
    localStorage.clear();
    blocked = new Set();
  });

  it('opens the area of the screen, and none on the fixed entries', async () => {
    const { router, openArea, fixedEntry } = await start('/contacts/9');
    expect(openArea.value.name).toBe('crm');
    await router.push('/overview');
    expect(openArea.value).toBeUndefined();
    expect(fixedEntry.value.name).toBe('overview');
  });

  it('keeps the area open on a screen of no area', async () => {
    const { router, openArea } = await start('/all');
    await router.push('/search');
    expect(openArea.value.name).toBe('service');
  });

  it('leads each area to its first screen, then to the last one used', async () => {
    const { router, linkOf } = await start('/overview');
    expect(linkOf('crm')).toEqual({ name: 'funnels' });
    await router.push('/contacts/9');
    await router.push('/all');
    expect(linkOf('crm')).toEqual({ name: 'contacts' });
    expect(linkOf('service')).toEqual({ name: 'all' });
    // A card of the hub page counts too.
    await router.push('/goals');
    expect(linkOf('crm')).toEqual({ name: 'goals' });
  });

  it('remembers after a reload, apart for each account and person', async () => {
    await start('/contacts');
    expect((await start('/overview')).linkOf('crm')).toEqual({
      name: 'contacts',
    });
    const other = await start('/overview', { key: '3:2' });
    expect(other.linkOf('crm')).toEqual({ name: 'funnels' });
    other.storageKey.value = '1:2';
    await nextTick();
    expect(other.linkOf('crm')).toEqual({ name: 'contacts' });
  });

  it('forgets a screen the person may not open any more', async () => {
    await start('/contacts');
    blocked.add('contacts');
    const { linkOf } = await start('/overview');
    expect(linkOf('crm')).toEqual({ name: 'funnels' });
  });

  it('forgets a list that is gone, like a deleted team', async () => {
    await start('/team/5');
    const areas = ref(buildAreas());
    const { linkOf } = await start('/overview', { areas });
    expect(linkOf('service')).toEqual({ name: 'team', params: { id: 5 } });
    areas.value[1].items[0].children.pop();
    await nextTick();
    expect(linkOf('service')).toEqual({ name: 'all' });
  });

  it('ignores something broken in the browser storage', async () => {
    localStorage.setItem('sidebarLastScreens', '{"1:2":');
    const { linkOf } = await start('/overview');
    expect(linkOf('crm')).toEqual({ name: 'funnels' });
  });
});

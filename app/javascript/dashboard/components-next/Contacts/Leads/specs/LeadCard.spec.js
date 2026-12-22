import { mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import LeadCard from '../LeadCard.vue';

const permission = vi.hoisted(() => ({ canEdit: true }));
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ can: () => permission.canEdit }),
}));
vi.mock('vue-router', async importOriginal => ({
  ...(await importOriginal()),
  useRoute: () => ({ params: { accountId: 1 } }),
}));

withFullI18n();

const LEAD = {
  id: 4,
  name: 'Ana',
  leadMark: {
    origin: 'manual',
    status: 'new',
    temperature: 'hot',
    openValueCents: 189000,
    owner: { id: 3, availableName: 'Bia Souza' },
  },
};

const mountCard = (lead = LEAD) =>
  mount(LeadCard, {
    props: { lead },
    global: {
      stubs: {
        RouterLink: { template: '<a><slot /></a>' },
        TeleportWithDirection: true,
      },
    },
  });

describe('LeadCard', () => {
  beforeEach(() => {
    permission.canEdit = true;
  });

  it('shows the open value, the owner and the temperature', () => {
    const text = mountCard().text();
    expect(text).toMatch(/R\$\s?1,890\.00/);
    expect(text).toContain('Bia Souza');
    expect(text).toContain('Hot');
  });

  it('moves without dragging only for who can edit contacts', () => {
    const move = '[data-testid="lead-card-move"]';
    expect(mountCard().find(move).exists()).toBe(true);

    permission.canEdit = false;
    const wrapper = mountCard();
    expect(wrapper.find(move).exists()).toBe(false);
    expect(wrapper.text()).toContain('Hot');
  });

  it('marks a temperature set by the system, for editors and readers', () => {
    const auto = '[data-testid="lead-temperature-auto"]';
    expect(mountCard().find(auto).exists()).toBe(false);

    const lead = {
      ...LEAD,
      leadMark: { ...LEAD.leadMark, temperatureAuto: true },
    };
    expect(mountCard(lead).find(auto).exists()).toBe(true);

    permission.canEdit = false;
    const wrapper = mountCard(lead);
    expect(wrapper.find(auto).exists()).toBe(true);
    expect(wrapper.html()).toContain('set automatically');
  });
});

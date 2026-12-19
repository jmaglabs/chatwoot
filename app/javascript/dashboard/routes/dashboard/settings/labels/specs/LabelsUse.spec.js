import { mount, flushPromises } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import { ref } from 'vue';
import LabelsPage from '../Index.vue';
import LabelUseSelect from '../LabelUseSelect.vue';

withFullI18n('pt_BR');

const { dispatch } = vi.hoisted(() => ({ dispatch: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch }),
  useStoreGetters: () => ({
    'labels/getLabels': ref([
      { id: 1, title: 'antiga', color: '#111111' },
      { id: 2, title: 'venda', color: '#222222', applies_to: 'conversation' },
      { id: 3, title: 'vip', color: '#333333', applies_to: 'contact' },
      { id: 4, title: 'geral', color: '#444444', applies_to: 'both' },
    ]),
    'labels/getUIFlags': ref({ isFetching: false }),
  }),
}));
vi.mock('dashboard/modules/command-bar/composables/usePageCommands', () => ({
  usePageCommands: vi.fn(),
  recordCommands: () => [],
}));
vi.mock('../../components/BaseSettingsHeader.vue', () => ({
  default: { props: ['title'], template: '<h1>{{ title }}</h1>' },
}));

const mountPage = () =>
  mount(LabelsPage, {
    global: {
      stubs: {
        AddLabel: true,
        EditLabel: true,
        'woot-modal': true,
        'woot-delete-modal': true,
        'woot-loading-state': true,
      },
      directives: { tooltip: () => {} },
    },
  });

const rowTitles = wrapper =>
  wrapper
    .findAll('tbody tr')
    .map(row => row.find('td').text())
    .sort();

describe('Settings > Labels by use', () => {
  it('shows the use of each label, old labels as both', async () => {
    const wrapper = mountPage();
    await flushPromises();
    const uses = wrapper
      .findAll('[data-testid="label-use"]')
      .map(b => b.text());
    expect(uses.sort()).toEqual(['Ambos', 'Ambos', 'Contato', 'Conversa']);
  });

  it('filters by tab, counting labels for both in each tab', async () => {
    const wrapper = mountPage();
    await flushPromises();
    const tabs = wrapper.findAll('[data-testid="label-use-tabs"] button');
    expect(tabs.map(tab => tab.text().replace(/\s+/g, ' '))).toEqual([
      'Todas (4)',
      'Conversas (3)',
      'Contatos (3)',
    ]);
    expect(rowTitles(wrapper)).toEqual(['antiga', 'geral', 'venda', 'vip']);

    await tabs[1].trigger('click');
    expect(rowTitles(wrapper)).toEqual(['antiga', 'geral', 'venda']);

    await tabs[2].trigger('click');
    expect(rowTitles(wrapper)).toEqual(['antiga', 'geral', 'vip']);
  });
});

describe('LabelUseSelect', () => {
  it('offers the three uses and updates the model', async () => {
    const wrapper = mount(LabelUseSelect, {
      props: {
        modelValue: 'both',
        'onUpdate:modelValue': value => wrapper.setProps({ modelValue: value }),
      },
    });
    const options = wrapper.findAll('option').map(option => option.text());
    expect(options).toEqual([
      'Contatos e conversas',
      'Só conversas',
      'Só contatos',
    ]);

    await wrapper.get('select').setValue('contact');
    expect(wrapper.props('modelValue')).toBe('contact');
  });
});

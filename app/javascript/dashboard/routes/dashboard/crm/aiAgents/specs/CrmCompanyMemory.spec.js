import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import CrmCompanyMemoriesAPI from 'dashboard/api/crmCompanyMemories';
import CrmCompanyMemory from '../components/CrmCompanyMemory.vue';

withFullI18n();

const mocks = vi.hoisted(() => ({ alert: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('dashboard/api/crmCompanyMemories', () => ({
  default: {
    get: vi.fn(),
    create: vi.fn(),
    update: vi.fn(),
    delete: vi.fn(),
  },
}));

vi.mock('dashboard/components-next/dialog/Dialog.vue', () => ({
  default: {
    props: ['title', 'description'],
    emits: ['confirm'],
    data: () => ({ isOpen: false }),
    methods: {
      open() {
        this.isOpen = true;
      },
      close() {
        this.isOpen = false;
      },
    },
    template: `<div>
      <div v-if="isOpen">
        <p data-testid="dialog-description">{{ description }}</p>
        <button type="button" data-testid="dialog-confirm" @click="$emit('confirm')" />
      </div>
      <slot name="description" /><slot />
    </div>`,
  },
}));

const fact = (overrides = {}) => ({
  id: 1,
  content: 'Atendemos das 9h às 18h.',
  active: true,
  source: 'manual',
  valid_until: null,
  expired: false,
  updated_at: 1797465600,
  updated_by: 'Ana',
  ...overrides,
});

const listed = (payload, meta = { max_content: 300, max_items: 30 }) =>
  CrmCompanyMemoriesAPI.get.mockResolvedValue({ data: { payload, meta } });

const id = name => `[data-testid="${name}"]`;
const rows = wrapper => wrapper.findAll(id('company-memory-row'));
const mountMemory = async (props = {}) => {
  const wrapper = mount(CrmCompanyMemory, {
    props,
    global: { stubs: { Spinner: true } },
  });
  await flushPromises();
  return wrapper;
};

describe('CrmCompanyMemory', () => {
  beforeEach(() => vi.clearAllMocks());

  it('lists the facts, with who saved each and what the AI uses', async () => {
    listed([
      fact(),
      fact({ id: 2, content: 'Fale de você.', active: false }),
      fact({ id: 3, valid_until: '2026-12-31', expired: true }),
      fact({ id: 4, valid_until: '2027-01-10' }),
    ]);
    const wrapper = await mountMemory();

    expect(wrapper.get(id('company-memory-count')).text()).toBe(
      '4 of 30 facts, 2 in use'
    );
    expect(rows(wrapper)[0].text()).toContain('Ana, ');
    expect(rows(wrapper)[0].find(id('company-memory-validity')).exists()).toBe(
      false
    );
    expect(rows(wrapper)[1].text()).toContain('Off');
    // The day itself, in any timezone.
    expect(rows(wrapper)[2].get(id('company-memory-validity')).text()).toBe(
      'Expired on 12/31/26'
    );
    expect(rows(wrapper)[3].get(id('company-memory-validity')).text()).toBe(
      'Valid until 1/10/27'
    );
  });

  it('adds the first fact', async () => {
    listed([]);
    CrmCompanyMemoriesAPI.create.mockResolvedValue({
      data: { payload: fact({ id: 7, content: 'Fale de você.' }) },
    });
    const wrapper = await mountMemory();

    expect(wrapper.find(id('company-memory-empty')).exists()).toBe(true);
    await wrapper.get(id('company-memory-new')).trigger('click');
    expect(
      wrapper.get(id('company-memory-save')).attributes('disabled')
    ).toBeDefined();
    await wrapper.get('textarea').setValue('  Fale de você. ');
    await wrapper.get(id('company-memory-form')).trigger('submit');
    await flushPromises();

    expect(CrmCompanyMemoriesAPI.create).toHaveBeenCalledWith({
      content: 'Fale de você.',
      valid_until: null,
      subject: null,
    });
    expect(rows(wrapper)).toHaveLength(1);
    expect(wrapper.find(id('company-memory-form')).exists()).toBe(false);
  });

  it('edits the text and takes the date away', async () => {
    listed([fact({ valid_until: '2026-12-31' })]);
    CrmCompanyMemoriesAPI.update.mockResolvedValue({
      data: { payload: fact({ content: 'Atendemos das 8h às 18h.' }) },
    });
    const wrapper = await mountMemory();
    await wrapper.get(id('company-memory-edit')).trigger('click');
    const date = wrapper.get('input[type="date"]');
    expect(date.element.value).toBe('2026-12-31');
    await date.setValue('');
    await wrapper.get('textarea').setValue('Atendemos das 8h às 18h.');
    await wrapper.get(id('company-memory-form')).trigger('submit');
    await flushPromises();

    expect(CrmCompanyMemoriesAPI.update).toHaveBeenCalledWith(1, {
      content: 'Atendemos das 8h às 18h.',
      valid_until: null,
      subject: null,
    });
    expect(rows(wrapper)[0].text()).toContain('Atendemos das 8h às 18h.');
  });

  it('keeps the text on the screen and says why when it is refused', async () => {
    listed([]);
    CrmCompanyMemoriesAPI.create.mockRejectedValue({
      response: { data: { message: 'Limite de fatos.' } },
    });
    const wrapper = await mountMemory();
    await wrapper.get(id('company-memory-new')).trigger('click');
    await wrapper.get('textarea').setValue('Fale de você.');
    await wrapper.get(id('company-memory-form')).trigger('submit');
    await flushPromises();

    expect(mocks.alert).toHaveBeenCalledWith('Limite de fatos.');
    expect(wrapper.get('textarea').element.value).toBe('Fale de você.');
  });

  it('turns a fact off and deletes it only after the confirmation', async () => {
    listed([fact()]);
    CrmCompanyMemoriesAPI.update.mockResolvedValue({
      data: { payload: fact({ active: false }) },
    });
    CrmCompanyMemoriesAPI.delete.mockResolvedValue({});
    const wrapper = await mountMemory();

    await wrapper.get(id('company-memory-active')).trigger('click');
    await flushPromises();
    expect(CrmCompanyMemoriesAPI.update).toHaveBeenCalledWith(1, {
      active: false,
    });
    expect(rows(wrapper)[0].text()).toContain('Off');

    await wrapper.get(id('company-memory-delete')).trigger('click');
    expect(CrmCompanyMemoriesAPI.delete).not.toHaveBeenCalled();
    await wrapper.get(id('dialog-confirm')).trigger('click');
    await flushPromises();
    expect(CrmCompanyMemoriesAPI.delete).toHaveBeenCalledWith(1);
    expect(wrapper.find(id('company-memory-empty')).exists()).toBe(true);
  });

  it('stops at the limit of facts', async () => {
    listed([fact()], { max_content: 300, max_items: 1 });
    const wrapper = await mountMemory();
    expect(
      wrapper.get(id('company-memory-new')).attributes('disabled')
    ).toBeDefined();
  });

  it('never shows a failed load as an empty memory', async () => {
    CrmCompanyMemoriesAPI.get.mockRejectedValueOnce(new Error('offline'));
    const wrapper = await mountMemory();

    expect(wrapper.find(id('company-memory-empty')).exists()).toBe(false);
    listed([fact()]);
    await wrapper.get(`${id('company-memory-error')} button`).trigger('click');
    await flushPromises();
    expect(rows(wrapper)).toHaveLength(1);
  });

  it('filters by the search and the subject, and files a fact', async () => {
    listed([
      fact({ subject: 'company' }),
      fact({ id: 2, content: 'Fale de você.' }),
    ]);
    CrmCompanyMemoriesAPI.update.mockResolvedValue({
      data: { payload: fact({ id: 2, subject: 'support' }) },
    });
    const wrapper = await mountMemory({ subject: 'none' });
    expect(rows(wrapper)).toHaveLength(1);

    await rows(wrapper)[0].get(id('knowledge-subject')).setValue('support');
    await flushPromises();
    expect(CrmCompanyMemoriesAPI.update).toHaveBeenCalledWith(2, {
      subject: 'support',
    });
    expect(wrapper.emitted('subjects').at(-1)).toEqual([
      { company: 1, support: 1 },
    ]);
    expect(wrapper.get(id('company-memory-no-results')).text()).toBe(
      'Nothing in this subject.'
    );

    await wrapper.setProps({ subject: '', search: 'nada disso' });
    expect(wrapper.get(id('company-memory-no-results')).text()).toBe(
      'No fact found.'
    );
  });
});

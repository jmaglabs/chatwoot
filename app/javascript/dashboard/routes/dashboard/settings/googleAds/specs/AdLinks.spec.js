import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import AdLinksAPI from 'dashboard/api/adLinks';
import AdLinks from '../components/AdLinks.vue';

const { alert, copy } = vi.hoisted(() => ({ alert: vi.fn(), copy: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('shared/helpers/clipboard', () => ({ copyTextToClipboard: copy }));
vi.mock('dashboard/api/adLinks', () => ({
  default: { get: vi.fn(), create: vi.fn(), update: vi.fn(), delete: vi.fn() },
}));
vi.mock('dashboard/components-next/dialog/Dialog.vue', () => ({
  default: {
    props: ['title'],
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
    template:
      '<button v-if="isOpen" class="confirm" @click="$emit(\'confirm\')">{{ title }}</button>',
  },
}));

withFullI18n('pt_BR');

const SUFFIX = 'c={campaignid}&g={adgroupid}&ad={creative}';
const inbox = { id: 3, name: 'Vendas', phone: '5511900000001' };
const link = (over = {}) => ({
  id: 7,
  name: 'Campanha de teste',
  title: 'Loja de teste',
  description: null,
  message: 'Oi',
  inbox_id: 3,
  inbox_name: 'Vendas',
  url: 'https://chat.example.com/l/abcdefghjk',
  clicks_count: 1,
  conversations_count: 0,
  ...over,
});

const mountLinks = async (links = [link()], inboxes = [inbox]) => {
  AdLinksAPI.get.mockResolvedValueOnce({
    data: {
      payload: links,
      meta: { inboxes, url_suffix: SUFFIX, max_links: 2 },
    },
  });
  const wrapper = mount(AdLinks);
  await flushPromises();
  return wrapper;
};
const find = (wrapper, id) => wrapper.find(`[data-testid="${id}"]`);

describe('Tracked links of the Google ads', () => {
  beforeEach(() => vi.clearAllMocks());

  it('shows each link with what to paste in Google Ads', async () => {
    const wrapper = await mountLinks();
    const text = find(wrapper, 'ad-link-7').text();
    expect(text).toContain('Campanha de teste');
    expect(text).toContain('1 clique no botão · 0 conversas');

    await find(wrapper, 'ad-link-copy-7').trigger('click');
    expect(copy).toHaveBeenLastCalledWith(link().url);
    await find(wrapper, 'ad-links-copy-suffix').trigger('click');
    expect(copy).toHaveBeenLastCalledWith(SUFFIX);
  });

  it('creates a link with a message ready to use', async () => {
    const wrapper = await mountLinks([]);
    expect(find(wrapper, 'ad-links-empty').exists()).toBe(true);
    expect(find(wrapper, 'ad-links-how').exists()).toBe(false);

    await find(wrapper, 'ad-links-new').trigger('click');
    expect(find(wrapper, 'ad-links-save').attributes('disabled')).toBeDefined();
    await wrapper.find('#ad-link-name').setValue('Novo');
    await wrapper.find('#ad-link-title').setValue('Loja');
    AdLinksAPI.create.mockResolvedValue({ data: { payload: link({ id: 8 }) } });
    await find(wrapper, 'ad-links-form').trigger('submit');
    await flushPromises();

    expect(AdLinksAPI.create).toHaveBeenCalledWith({
      name: 'Novo',
      title: 'Loja',
      description: '',
      message: 'Olá! Vi o anúncio e quero saber mais.',
      inbox_id: 3,
    });
    expect(find(wrapper, 'ad-links-form').exists()).toBe(false);
    expect(find(wrapper, 'ad-link-8').exists()).toBe(true);
  });

  it('changes a link and keeps the form when the server refuses', async () => {
    const wrapper = await mountLinks();
    await find(wrapper, 'ad-link-edit-7').trigger('click');
    await wrapper.find('#ad-link-name').setValue('Outro nome');
    AdLinksAPI.update.mockRejectedValueOnce({
      response: { data: { message: 'O nome pode ter até 100 letras.' } },
    });
    await find(wrapper, 'ad-links-form').trigger('submit');
    await flushPromises();
    expect(find(wrapper, 'ad-links-error').text()).toContain('até 100 letras');
    expect(wrapper.find('#ad-link-name').element.value).toBe('Outro nome');

    AdLinksAPI.update.mockResolvedValue({
      data: { payload: link({ name: 'Outro nome' }) },
    });
    await find(wrapper, 'ad-links-form').trigger('submit');
    await flushPromises();
    expect(AdLinksAPI.update).toHaveBeenLastCalledWith(
      7,
      expect.objectContaining({ name: 'Outro nome', description: '' })
    );
    expect(find(wrapper, 'ad-link-7').text()).toContain('Outro nome');
  });

  it('deletes only after the confirmation', async () => {
    AdLinksAPI.delete.mockResolvedValue({});
    const wrapper = await mountLinks();
    await find(wrapper, 'ad-link-delete-7').trigger('click');
    expect(AdLinksAPI.delete).not.toHaveBeenCalled();
    expect(wrapper.find('.confirm').text()).toContain('Campanha de teste');

    await wrapper.find('.confirm').trigger('click');
    await flushPromises();
    expect(AdLinksAPI.delete).toHaveBeenCalledWith(7);
    expect(find(wrapper, 'ad-link-7').exists()).toBe(false);
    expect(wrapper.find('.confirm').exists()).toBe(false);
  });

  it('says that the link was not deleted', async () => {
    AdLinksAPI.delete.mockRejectedValueOnce(new Error('x'));
    const wrapper = await mountLinks();
    await find(wrapper, 'ad-link-delete-7').trigger('click');
    await wrapper.find('.confirm').trigger('click');
    await flushPromises();
    expect(find(wrapper, 'ad-links-error').text()).toContain(
      'Não deu para apagar o link'
    );
    expect(find(wrapper, 'ad-link-7').exists()).toBe(true);
  });

  it('ties the inbox label to its select', async () => {
    const wrapper = await mountLinks();
    expect(find(wrapper, 'ad-links-full').exists()).toBe(false);
    await find(wrapper, 'ad-links-new').trigger('click');
    const label = wrapper.find('label[for="ad-link-inbox"]');
    expect(label.text()).toBe('Caixa do WhatsApp');
    expect(wrapper.find('select').attributes('id')).toBe('ad-link-inbox');
  });

  it('says when no link can be created', async () => {
    let wrapper = await mountLinks([], []);
    expect(find(wrapper, 'ad-links-no-inbox').exists()).toBe(true);
    expect(find(wrapper, 'ad-links-new').exists()).toBe(false);

    wrapper = await mountLinks([link(), link({ id: 8 })]);
    expect(find(wrapper, 'ad-links-new').attributes('disabled')).toBeDefined();
    expect(find(wrapper, 'ad-links-full').text()).toBe(
      'Esta conta já tem 2 links. Apague um para criar outro.'
    );
  });

  it('offers to load again', async () => {
    AdLinksAPI.get.mockRejectedValueOnce(new Error('x'));
    const wrapper = mount(AdLinks);
    await flushPromises();
    AdLinksAPI.get.mockResolvedValueOnce({
      data: { payload: [link()], meta: { inboxes: [inbox], max_links: 2 } },
    });
    await find(wrapper, 'ad-links-retry').trigger('click');
    await flushPromises();
    expect(find(wrapper, 'ad-link-7').exists()).toBe(true);
  });
});

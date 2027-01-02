import { enableAutoUnmount, flushPromises, mount } from '@vue/test-utils';
import QRCode from 'qrcode';
import ShortLinksAPI from 'dashboard/api/shortLinks';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import PaginationFooter from 'dashboard/components-next/pagination/PaginationFooter.vue';
import ShortLinksPage from '../pages/ShortLinksPage.vue';
import {
  DialogStub,
  LINKS_BASE,
  LIST_PATH,
  PageStub,
  REPORT_PATH,
  RowMenuStub,
  aLink,
  allById,
  button,
  byId,
  field,
  linksRouter,
  linksStore,
  pending,
  refusal,
  speak,
} from './helpers';

const alert = vi.hoisted(() => vi.fn());

vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/api/shortLinks', () => ({
  default: {
    get: vi.fn(),
    create: vi.fn(),
    update: vi.fn(),
    delete: vi.fn(),
    campaigns: vi.fn(),
  },
}));
vi.mock('shared/helpers/clipboard', () => ({ copyTextToClipboard: vi.fn() }));
vi.mock('qrcode', () => ({ default: { toDataURL: vi.fn() } }));

enableAutoUnmount(afterEach);

const IMAGE = 'data:image/png;base64,QUJD';
const other = aLink({
  id: 6,
  slug: 'outro',
  short_url: `${LINKS_BASE}/outro`,
  title: 'Outro link',
});
const fresh = aLink({
  id: 9,
  slug: 'novo',
  short_url: `${LINKS_BASE}/novo`,
  destination_url: 'https://www.exemplo.com/nova',
  target_url: 'https://www.exemplo.com/nova',
  title: null,
});
const many = count =>
  Array.from({ length: count }, (_, index) =>
    aLink({
      id: index + 1,
      slug: `link-${index + 1}`,
      short_url: `${LINKS_BASE}/link-${index + 1}`,
      title: `Link ${index + 1}`,
    })
  );

// The answer of the list: `count` is what the filters found, `total` is
// everything the account has.
const listed = (payload, meta = {}) => ({
  data: {
    payload,
    meta: {
      count: payload.length,
      current_page: 1,
      per_page: 25,
      total: payload.length,
      max_links: 5000,
      base_url: LINKS_BASE,
      ...meta,
    },
  },
});
const canceled = () =>
  Object.assign(new Error('canceled'), { name: 'CanceledError' });

const show = async ({ path = LIST_PATH, locale = 'pt_BR' } = {}) => {
  speak(locale);
  const router = await linksRouter(path);
  const wrapper = mount(ShortLinksPage, {
    global: {
      plugins: [router, linksStore()],
      stubs: {
        CrmPageLayout: PageStub,
        Dialog: DialogStub,
        RowMenu: RowMenuStub,
      },
    },
  });
  await flushPromises();
  return { wrapper, router };
};

// What each request of the list asked for.
const asked = () =>
  ShortLinksAPI.get.mock.calls.map(([{ signal, ...params }]) => params);
const lastSignal = () => ShortLinksAPI.get.mock.calls.at(-1)[0].signal;
const rows = wrapper => allById(wrapper, 'short-link');
const labels = wrapper =>
  allById(wrapper, 'short-link-label').map(label => label.text());
const states = wrapper =>
  allById(wrapper, 'short-link-state').map(state => state.text());
const titles = wrapper =>
  allById(wrapper, 'dialog-title').map(title => title.text());
const tabs = wrapper => wrapper.get('[role="group"]').findAll('button');
const tab = (wrapper, text) =>
  tabs(wrapper).find(found => found.text() === text);
const pressed = wrapper =>
  tabs(wrapper)
    .filter(found => found.attributes('aria-pressed') === 'true')
    .map(found => found.text());
const choose = async (wrapper, index, key) => {
  await rows(wrapper)[index].get(`[data-menu="${key}"]`).trigger('click');
  await flushPromises();
};
const isHeld = (wrapper, index) =>
  rows(wrapper)
    [index].findAll('[data-menu]')
    .every(item => item.element.disabled);
const footer = wrapper => wrapper.findComponent(PaginationFooter);
const nextPage = async wrapper => {
  await footer(wrapper).findAll('button')[2].trigger('click');
  await flushPromises();
};
const submit = async wrapper => {
  await wrapper.get('form').trigger('submit');
  await flushPromises();
};
const search = wrapper => field(wrapper, 'short-links-search');

describe('ShortLinksPage', () => {
  beforeEach(() => {
    ShortLinksAPI.get.mockResolvedValue(listed([aLink(), other]));
    ShortLinksAPI.create.mockResolvedValue({ data: { payload: fresh } });
    ShortLinksAPI.update.mockResolvedValue({ data: { payload: aLink() } });
    ShortLinksAPI.delete.mockResolvedValue({});
    ShortLinksAPI.campaigns.mockResolvedValue({
      data: { payload: [], meta: { sources: [], mediums: [] } },
    });
    copyTextToClipboard.mockResolvedValue();
    QRCode.toDataURL.mockResolvedValue(IMAGE);
  });

  afterEach(() => {
    vi.useRealTimers();
  });

  describe('the list', () => {
    it('loads the first page of the links, the newest first', async () => {
      const { wrapper } = await show();

      expect(asked()).toEqual([{ sort: 'recent', page: 1 }]);
      expect(lastSignal()).toBeInstanceOf(AbortSignal);
      expect(wrapper.get('h1').text()).toBe('Links curtos');
      expect(byId(wrapper, 'page-description').text()).toBe(
        'Crie endereços curtos para divulgar e veja quantas vezes cada um foi aberto.'
      );
      expect(labels(wrapper)).toEqual(['Promoção de inverno', 'Outro link']);
      expect(byId(wrapper, 'new-short-link').text()).toBe('Novo link');
      expect(byId(wrapper, 'new-short-link').element.disabled).toBe(false);
      expect(byId(wrapper, 'short-links-limit').exists()).toBe(false);
      expect(byId(wrapper, 'short-links-campaign').exists()).toBe(false);
      expect(footer(wrapper).exists()).toBe(false);
    });

    it('tells that the list is loading', async () => {
      const request = pending();
      ShortLinksAPI.get.mockReturnValue(request.promise);
      const { wrapper } = await show();

      expect(wrapper.get('[role="status"]').text()).toBe('Carregando a lista');
      expect(byId(wrapper, 'new-short-link').exists()).toBe(false);
      expect(wrapper.find('[role="group"]').exists()).toBe(false);

      request.answer(listed([aLink()]));
      await flushPromises();

      expect(wrapper.find('[role="status"]').exists()).toBe(false);
      expect(labels(wrapper)).toEqual(['Promoção de inverno']);
    });

    it('invites to create the first link in an account without links', async () => {
      ShortLinksAPI.get.mockResolvedValue(listed([]));
      const { wrapper } = await show();

      expect(wrapper.get('main').text()).toContain('Nenhum link curto ainda');
      expect(wrapper.get('main').text()).toContain(
        'Crie um link curto para divulgar um endereço e contar quantas vezes ele foi aberto.'
      );
      expect(byId(wrapper, 'new-short-link').exists()).toBe(false);
      expect(byId(wrapper, 'short-links-search').exists()).toBe(false);
      expect(wrapper.find('[role="group"]').exists()).toBe(false);

      const first = byId(wrapper, 'first-short-link');
      expect(first.text()).toBe('Novo link');
      await first.trigger('click');
      await flushPromises();

      expect(titles(wrapper)).toEqual(['Novo link curto']);
    });

    it('tells when the links could not be loaded and tries again', async () => {
      ShortLinksAPI.get.mockRejectedValueOnce(new Error('network'));
      const { wrapper } = await show();

      expect(wrapper.get('[role="alert"]').text()).toBe(
        'Não foi possível carregar os links.'
      );
      expect(rows(wrapper)).toHaveLength(0);

      await button(wrapper, 'Tentar de novo').trigger('click');
      await flushPromises();

      expect(ShortLinksAPI.get).toHaveBeenCalledTimes(2);
      expect(wrapper.find('[role="alert"]').exists()).toBe(false);
      expect(labels(wrapper)).toEqual(['Promoção de inverno', 'Outro link']);
    });

    it('keeps the filter when a later load fails and is tried again', async () => {
      const { wrapper } = await show();
      ShortLinksAPI.get.mockRejectedValueOnce(new Error('network'));

      await tab(wrapper, 'Desativados').trigger('click');
      await flushPromises();

      expect(wrapper.get('[role="alert"]').text()).toBe(
        'Não foi possível carregar os links.'
      );

      await button(wrapper, 'Tentar de novo').trigger('click');
      await flushPromises();

      expect(asked().at(-1)).toEqual({ state: 'off', sort: 'recent', page: 1 });
      expect(wrapper.find('[role="alert"]').exists()).toBe(false);
      expect(pressed(wrapper)).toEqual(['Desativados']);
    });

    it('marks the list as busy while it loads again', async () => {
      const { wrapper } = await show();
      const request = pending();
      ShortLinksAPI.get.mockReturnValueOnce(request.promise);

      await tab(wrapper, 'Ativos').trigger('click');
      await flushPromises();

      expect(wrapper.get('[aria-busy]').attributes('aria-busy')).toBe('true');
      expect(rows(wrapper)).toHaveLength(2);

      request.answer(listed([aLink()], { total: 2 }));
      await flushPromises();

      expect(wrapper.get('[aria-busy]').attributes('aria-busy')).toBe('false');
      expect(rows(wrapper)).toHaveLength(1);
    });

    it('shows only the answer of the last request', async () => {
      const { wrapper } = await show();
      const slow = pending();
      ShortLinksAPI.get.mockReturnValueOnce(slow.promise);
      await tab(wrapper, 'Desativados').trigger('click');
      await flushPromises();
      const slowSignal = lastSignal();
      expect(slowSignal.aborted).toBe(false);

      ShortLinksAPI.get.mockResolvedValueOnce(listed([other], { total: 2 }));
      await tab(wrapper, 'Expirados').trigger('click');
      await flushPromises();

      expect(slowSignal.aborted).toBe(true);
      slow.fail(canceled());
      await flushPromises();

      expect(labels(wrapper)).toEqual(['Outro link']);
      expect(wrapper.find('[role="alert"]').exists()).toBe(false);
      expect(wrapper.get('[aria-busy]').attributes('aria-busy')).toBe('false');
    });
  });

  describe('the filters', () => {
    it('filters by the state of the link', async () => {
      const { wrapper } = await show();

      expect(wrapper.get('[role="group"]').attributes('aria-label')).toBe(
        'Filtrar por situação'
      );
      expect(tabs(wrapper).map(found => found.text())).toEqual([
        'Todos',
        'Ativos',
        'Desativados',
        'Expirados',
        'Limite atingido',
      ]);
      expect(pressed(wrapper)).toEqual(['Todos']);

      await tab(wrapper, 'Expirados').trigger('click');
      await flushPromises();

      expect(asked()).toHaveLength(2);
      expect(asked().at(-1)).toEqual({
        state: 'expired',
        sort: 'recent',
        page: 1,
      });
      expect(pressed(wrapper)).toEqual(['Expirados']);

      await tab(wrapper, 'Todos').trigger('click');
      await flushPromises();

      expect(asked()).toHaveLength(3);
      expect(asked().at(-1)).toEqual({ sort: 'recent', page: 1 });
    });

    it('filters the links that reached their limit of clicks', async () => {
      const { wrapper } = await show();

      await tab(wrapper, 'Limite atingido').trigger('click');
      await flushPromises();

      expect(asked().at(-1)).toEqual({
        state: 'limit_reached',
        sort: 'recent',
        page: 1,
      });
      expect(pressed(wrapper)).toEqual(['Limite atingido']);
    });

    it('searches a moment after the typing stops', async () => {
      vi.useFakeTimers();
      const { wrapper } = await show();

      expect(search(wrapper).attributes('placeholder')).toBe(
        'Buscar por nome, final ou destino'
      );
      expect(search(wrapper).attributes('aria-label')).toBe(
        'Buscar por nome, final ou destino'
      );

      await search(wrapper).setValue('inv');
      await vi.advanceTimersByTimeAsync(200);
      await search(wrapper).setValue('  inverno ');
      await vi.advanceTimersByTimeAsync(299);
      await flushPromises();

      expect(ShortLinksAPI.get).toHaveBeenCalledTimes(1);

      await vi.advanceTimersByTimeAsync(1);
      await flushPromises();

      expect(asked()).toHaveLength(2);
      expect(asked().at(-1)).toEqual({ q: 'inverno', sort: 'recent', page: 1 });
    });

    it('does not search for spaces alone', async () => {
      vi.useFakeTimers();
      const { wrapper } = await show();

      await search(wrapper).setValue('   ');
      await vi.advanceTimersByTimeAsync(300);
      await flushPromises();

      expect(ShortLinksAPI.get).toHaveBeenCalledTimes(1);
    });

    it('tells when nothing is found and clears the search and the filters', async () => {
      vi.useFakeTimers();
      const { wrapper } = await show();
      ShortLinksAPI.get.mockResolvedValue(listed([], { total: 2 }));

      await tab(wrapper, 'Desativados').trigger('click');
      await search(wrapper).setValue('nada');
      await vi.advanceTimersByTimeAsync(300);
      await flushPromises();

      expect(asked().at(-1)).toEqual({
        q: 'nada',
        state: 'off',
        sort: 'recent',
        page: 1,
      });
      expect(rows(wrapper)).toHaveLength(0);
      expect(wrapper.get('[role="status"]').text()).toBe(
        'Nenhum link encontrado.'
      );
      // The account has links: the button at the top stays.
      expect(byId(wrapper, 'new-short-link').exists()).toBe(true);

      ShortLinksAPI.get.mockResolvedValue(listed([aLink(), other]));
      await button(wrapper, 'Limpar busca e filtros').trigger('click');
      await flushPromises();

      expect(asked().at(-1)).toEqual({ sort: 'recent', page: 1 });
      expect(search(wrapper).element.value).toBe('');
      expect(pressed(wrapper)).toEqual(['Todos']);
      expect(rows(wrapper)).toHaveLength(2);

      const before = ShortLinksAPI.get.mock.calls.length;
      await vi.advanceTimersByTimeAsync(300);
      await flushPromises();

      expect(ShortLinksAPI.get).toHaveBeenCalledTimes(before);
    });

    it('orders by the most clicked', async () => {
      const { wrapper } = await show();
      const order = wrapper.get('[data-testid="short-links-sort"] select');

      expect(order.attributes('aria-label')).toBe('Ordem da lista');
      expect(order.findAll('option').map(option => option.text())).toEqual([
        'Mais recentes',
        'Mais cliques',
      ]);
      expect(order.element.value).toBe('recent');

      await order.setValue('clicks');
      await flushPromises();

      expect(asked()).toHaveLength(2);
      expect(asked().at(-1)).toEqual({ sort: 'clicks', page: 1 });
    });
  });

  describe('a campaign in the address', () => {
    it('shows only the links of that campaign', async () => {
      const { wrapper } = await show({ path: `${LIST_PATH}?campaign=inverno` });

      expect(asked()).toEqual([
        { campaign: 'inverno', sort: 'recent', page: 1 },
      ]);
      expect(byId(wrapper, 'short-links-campaign').get('span').text()).toBe(
        'Campanha: inverno'
      );
      expect(byId(wrapper, 'short-links-campaign-clear').text()).toBe(
        'Ver os links de todas as campanhas'
      );
    });

    it('goes back to every link', async () => {
      const { wrapper, router } = await show({
        path: `${LIST_PATH}?campaign=inverno`,
      });

      await byId(wrapper, 'short-links-campaign-clear').trigger('click');
      await flushPromises();

      expect(router.currentRoute.value.fullPath).toBe(LIST_PATH);
      expect(asked()).toHaveLength(2);
      expect(asked().at(-1)).toEqual({ sort: 'recent', page: 1 });
      expect(byId(wrapper, 'short-links-campaign').exists()).toBe(false);
    });

    it('follows the address when it changes', async () => {
      const { wrapper, router } = await show();

      await router.push(`${LIST_PATH}?campaign=verao`);
      await flushPromises();

      expect(asked().at(-1)).toEqual({
        campaign: 'verao',
        sort: 'recent',
        page: 1,
      });
      expect(byId(wrapper, 'short-links-campaign').get('span').text()).toBe(
        'Campanha: verao'
      );
    });

    it('leaves the campaign when the search and the filters are cleared', async () => {
      ShortLinksAPI.get.mockResolvedValue(listed([], { total: 2 }));
      const { wrapper, router } = await show({
        path: `${LIST_PATH}?campaign=antiga`,
      });

      expect(wrapper.get('[role="status"]').text()).toBe(
        'Nenhum link encontrado.'
      );

      ShortLinksAPI.get.mockResolvedValue(listed([aLink(), other]));
      await button(wrapper, 'Limpar busca e filtros').trigger('click');
      await flushPromises();

      expect(router.currentRoute.value.fullPath).toBe(LIST_PATH);
      expect(asked().at(-1)).toEqual({ sort: 'recent', page: 1 });
      expect(rows(wrapper)).toHaveLength(2);
    });

    it('takes no campaign from an address with more than one', async () => {
      const { wrapper } = await show({
        path: `${LIST_PATH}?campaign=inverno&campaign=verao`,
      });

      expect(asked()).toEqual([{ sort: 'recent', page: 1 }]);
      expect(byId(wrapper, 'short-links-campaign').exists()).toBe(false);
    });
  });

  describe('the pages', () => {
    beforeEach(() => {
      ShortLinksAPI.get.mockResolvedValue(
        listed(many(25), { count: 60, total: 60 })
      );
    });

    it('tells how many links there are and goes to the next page', async () => {
      const { wrapper } = await show();

      expect(rows(wrapper)).toHaveLength(25);
      expect(footer(wrapper).text()).toContain('Mostrando 1 - 25 de 60 links');

      await nextPage(wrapper);

      expect(asked()).toHaveLength(2);
      expect(asked().at(-1)).toEqual({ sort: 'recent', page: 2 });
      expect(footer(wrapper).text()).toContain('Mostrando 26 - 50 de 60 links');
    });

    it('has no pages when everything fits in one', async () => {
      ShortLinksAPI.get.mockResolvedValue(
        listed(many(25), { count: 25, total: 60 })
      );
      const { wrapper } = await show();

      expect(rows(wrapper)).toHaveLength(25);
      expect(footer(wrapper).exists()).toBe(false);
    });

    it('goes back to the first page when a filter changes', async () => {
      const { wrapper } = await show();
      await nextPage(wrapper);

      await tab(wrapper, 'Ativos').trigger('click');
      await flushPromises();

      expect(asked()).toHaveLength(3);
      expect(asked().at(-1)).toEqual({ state: 'on', sort: 'recent', page: 1 });
    });

    it('goes back to the first page when the order changes', async () => {
      const { wrapper } = await show();
      await nextPage(wrapper);

      await wrapper
        .get('[data-testid="short-links-sort"] select')
        .setValue('clicks');
      await flushPromises();

      expect(asked()).toHaveLength(3);
      expect(asked().at(-1)).toEqual({ sort: 'clicks', page: 1 });
    });

    it('goes back to the first page when a later page has nothing left', async () => {
      ShortLinksAPI.get
        .mockResolvedValueOnce(listed(many(25), { count: 26, total: 26 }))
        .mockResolvedValueOnce(
          listed([], { count: 25, total: 25, current_page: 2 })
        )
        .mockResolvedValueOnce(listed(many(25), { count: 25, total: 25 }));
      const { wrapper } = await show();

      await nextPage(wrapper);

      expect(asked().map(({ page }) => page)).toEqual([1, 2, 1]);
      expect(rows(wrapper)).toHaveLength(25);
      expect(footer(wrapper).exists()).toBe(false);
    });
  });

  describe('the limit of the account', () => {
    it('tells that no more links fit and holds the button', async () => {
      ShortLinksAPI.get.mockResolvedValue(listed([aLink()], { total: 5000 }));
      const { wrapper } = await show();

      const notice = byId(wrapper, 'short-links-limit');
      expect(notice.text()).toBe(
        'Esta conta chegou ao limite de 5.000 links curtos. Apague os que não usa mais para criar outros.'
      );
      expect(notice.attributes('role')).toBe('status');
      expect(byId(wrapper, 'new-short-link').element.disabled).toBe(true);
    });

    it('says nothing one link before the limit', async () => {
      ShortLinksAPI.get.mockResolvedValue(listed([aLink()], { total: 4999 }));
      const { wrapper } = await show();

      expect(byId(wrapper, 'short-links-limit').exists()).toBe(false);
      expect(byId(wrapper, 'new-short-link').element.disabled).toBe(false);
    });
  });

  describe('copying', () => {
    it('copies the whole address of the link', async () => {
      const { wrapper } = await show();

      await rows(wrapper)[1]
        .get('[data-testid="short-link-copy"]')
        .trigger('click');
      await flushPromises();

      expect(copyTextToClipboard).toHaveBeenCalledTimes(1);
      expect(copyTextToClipboard).toHaveBeenCalledWith(
        'https://links.exemplo.com/outro'
      );
      expect(alert).toHaveBeenCalledTimes(1);
      expect(alert).toHaveBeenCalledWith('Link copiado.');
    });

    it('tells how to copy when the device does not allow it', async () => {
      copyTextToClipboard.mockRejectedValue(new Error('denied'));
      const { wrapper } = await show();

      await rows(wrapper)[0]
        .get('[data-testid="short-link-copy"]')
        .trigger('click');
      await flushPromises();

      expect(alert).toHaveBeenCalledTimes(1);
      expect(alert).toHaveBeenCalledWith(
        'Não foi possível copiar. Selecione o link e copie pelo aparelho.'
      );
    });
  });

  describe('the QR code', () => {
    it('shows the QR code of a link and copies from there', async () => {
      const { wrapper } = await show();

      await rows(wrapper)[1]
        .get('[data-testid="short-link-share-open"]')
        .trigger('click');
      await flushPromises();

      expect(titles(wrapper)).toEqual(['Compartilhar link']);
      expect(byId(wrapper, 'short-link-share-url').text()).toBe(
        'links.exemplo.com/outro'
      );
      expect(QRCode.toDataURL).toHaveBeenCalledWith(
        'https://links.exemplo.com/outro',
        expect.any(Object)
      );
      expect(byId(wrapper, 'short-link-qr').attributes('src')).toBe(IMAGE);

      await byId(wrapper, 'short-link-share-copy').trigger('click');
      await flushPromises();

      expect(copyTextToClipboard).toHaveBeenCalledWith(
        'https://links.exemplo.com/outro'
      );
      expect(alert).toHaveBeenCalledWith('Link copiado.');

      await byId(wrapper, 'dialog-cancel').trigger('click');

      expect(titles(wrapper)).toEqual([]);
    });
  });

  describe('turning a link off and on', () => {
    it('turns a link off and shows the list again', async () => {
      const { wrapper } = await show();
      ShortLinksAPI.get.mockResolvedValue(
        listed([aLink({ active: false, state: 'off' }), other])
      );

      await choose(wrapper, 0, 'off');

      expect(ShortLinksAPI.update).toHaveBeenCalledTimes(1);
      expect(ShortLinksAPI.update).toHaveBeenCalledWith(5, { active: false });
      expect(alert).toHaveBeenCalledWith(
        'Link desativado. Ele não abre até ser ativado de novo.'
      );
      expect(ShortLinksAPI.get).toHaveBeenCalledTimes(2);
      expect(states(wrapper)).toEqual(['Desativado', 'Ativo']);
    });

    it('turns a link on', async () => {
      ShortLinksAPI.get.mockResolvedValue(
        listed([aLink({ active: false, state: 'off' }), other])
      );
      const { wrapper } = await show();
      ShortLinksAPI.get.mockResolvedValue(listed([aLink(), other]));

      await choose(wrapper, 0, 'on');

      expect(ShortLinksAPI.update).toHaveBeenCalledWith(5, { active: true });
      expect(alert).toHaveBeenCalledWith('Link ativado.');
      expect(states(wrapper)).toEqual(['Ativo', 'Ativo']);
    });

    it('holds the menu of that link, and other changes, until it is done', async () => {
      const request = pending();
      ShortLinksAPI.update.mockReturnValue(request.promise);
      const { wrapper } = await show();

      await choose(wrapper, 0, 'off');

      expect(isHeld(wrapper, 0)).toBe(true);
      expect(isHeld(wrapper, 1)).toBe(false);

      await choose(wrapper, 1, 'off');

      expect(ShortLinksAPI.update).toHaveBeenCalledTimes(1);

      request.answer({ data: { payload: aLink() } });
      await flushPromises();

      expect(isHeld(wrapper, 0)).toBe(false);

      await choose(wrapper, 1, 'off');

      expect(ShortLinksAPI.update).toHaveBeenCalledTimes(2);
      expect(ShortLinksAPI.update).toHaveBeenLastCalledWith(6, {
        active: false,
      });
    });

    it('tells why the link was not changed', async () => {
      ShortLinksAPI.update.mockRejectedValue(
        refusal({ message: 'Este link não existe mais.' })
      );
      const { wrapper } = await show();

      await choose(wrapper, 0, 'off');

      expect(alert).toHaveBeenCalledTimes(1);
      expect(alert).toHaveBeenCalledWith('Este link não existe mais.');
      expect(ShortLinksAPI.get).toHaveBeenCalledTimes(1);
      expect(isHeld(wrapper, 0)).toBe(false);
    });

    it('tells to try again when there is no reason', async () => {
      ShortLinksAPI.update.mockRejectedValue(new Error('network'));
      const { wrapper } = await show();

      await choose(wrapper, 0, 'off');

      expect(alert).toHaveBeenCalledWith(
        'Não foi possível concluir. Tente de novo.'
      );
    });
  });

  describe('deleting', () => {
    const confirmation = wrapper =>
      wrapper.find('[data-testid="dialog"][data-type="alert"]');

    it('asks before deleting, with the address of the link', async () => {
      const { wrapper } = await show();

      expect(confirmation(wrapper).exists()).toBe(false);

      await choose(wrapper, 0, 'delete');

      const question = confirmation(wrapper);
      expect(question.get('[data-testid="dialog-title"]').text()).toBe(
        'Apagar este link?'
      );
      const warning = question.get('[data-testid="short-link-delete-text"]');
      expect(warning.text()).toBe(
        'O link links.exemplo.com/promo para de abrir e os cliques dele saem do relatório. Não dá para desfazer.'
      );
      // The address is read letter by letter: no x drawn as a multiplication sign.
      expect(warning.classes()).toContain(
        '[font-variant-ligatures:no-contextual]'
      );
      expect(question.get('[data-testid="dialog-confirm"]').text()).toBe(
        'Apagar'
      );
      expect(question.get('[data-testid="dialog-cancel"]').text()).toBe(
        'Cancelar'
      );
      expect(ShortLinksAPI.delete).not.toHaveBeenCalled();
    });

    it('deletes the link and shows the list again', async () => {
      const { wrapper } = await show();
      await choose(wrapper, 0, 'delete');
      ShortLinksAPI.get.mockResolvedValue(listed([other]));

      await submit(wrapper);

      expect(ShortLinksAPI.delete).toHaveBeenCalledTimes(1);
      expect(ShortLinksAPI.delete).toHaveBeenCalledWith(5);
      expect(alert).toHaveBeenCalledWith('Link apagado.');
      expect(confirmation(wrapper).exists()).toBe(false);
      expect(ShortLinksAPI.get).toHaveBeenCalledTimes(2);
      expect(labels(wrapper)).toEqual(['Outro link']);
    });

    it('deletes nothing when the person gives up', async () => {
      const { wrapper } = await show();
      await choose(wrapper, 0, 'delete');

      await byId(wrapper, 'dialog-cancel').trigger('click');
      await flushPromises();

      expect(confirmation(wrapper).exists()).toBe(false);
      expect(ShortLinksAPI.delete).not.toHaveBeenCalled();
      expect(ShortLinksAPI.get).toHaveBeenCalledTimes(1);
      expect(rows(wrapper)).toHaveLength(2);
    });

    it('deletes only once while the answer does not come', async () => {
      const request = pending();
      ShortLinksAPI.delete.mockReturnValue(request.promise);
      const { wrapper } = await show();
      await choose(wrapper, 1, 'delete');

      await submit(wrapper);

      expect(byId(wrapper, 'dialog-confirm').attributes('data-loading')).toBe(
        ''
      );

      await submit(wrapper);

      expect(ShortLinksAPI.delete).toHaveBeenCalledTimes(1);
      expect(ShortLinksAPI.delete).toHaveBeenCalledWith(6);

      request.answer({});
      await flushPromises();

      expect(confirmation(wrapper).exists()).toBe(false);
    });

    it('keeps the question open when the link could not be deleted', async () => {
      ShortLinksAPI.delete.mockRejectedValueOnce(
        refusal({ message: 'Você não tem permissão para apagar este link.' })
      );
      const { wrapper } = await show();
      await choose(wrapper, 0, 'delete');

      await submit(wrapper);

      expect(alert).toHaveBeenCalledWith(
        'Você não tem permissão para apagar este link.'
      );
      expect(confirmation(wrapper).exists()).toBe(true);
      expect(
        byId(wrapper, 'dialog-confirm').attributes('data-loading')
      ).toBeUndefined();
      expect(ShortLinksAPI.get).toHaveBeenCalledTimes(1);

      await submit(wrapper);

      expect(ShortLinksAPI.delete).toHaveBeenCalledTimes(2);
      expect(alert).toHaveBeenLastCalledWith('Link apagado.');
      expect(confirmation(wrapper).exists()).toBe(false);
    });

    it('goes back to the first page when the last link of a page is deleted', async () => {
      const last = aLink({
        id: 26,
        slug: 'link-26',
        short_url: `${LINKS_BASE}/link-26`,
        title: 'Link 26',
      });
      ShortLinksAPI.get
        .mockResolvedValueOnce(listed(many(25), { count: 26, total: 26 }))
        .mockResolvedValueOnce(
          listed([last], { count: 26, total: 26, current_page: 2 })
        )
        .mockResolvedValueOnce(
          listed([], { count: 25, total: 25, current_page: 2 })
        )
        .mockResolvedValueOnce(listed(many(25), { count: 25, total: 25 }));
      const { wrapper } = await show();
      await nextPage(wrapper);

      expect(labels(wrapper)).toEqual(['Link 26']);

      await choose(wrapper, 0, 'delete');
      await submit(wrapper);

      expect(ShortLinksAPI.delete).toHaveBeenCalledWith(26);
      expect(asked().map(({ page }) => page)).toEqual([1, 2, 2, 1]);
      expect(rows(wrapper)).toHaveLength(25);
    });
  });

  describe('a new link', () => {
    const create = async wrapper => {
      await byId(wrapper, 'new-short-link').trigger('click');
      await flushPromises();
      await field(wrapper, 'short-link-destination').setValue(
        'https://www.exemplo.com/nova'
      );
      await field(wrapper, 'short-link-ending').setValue('novo');
    };

    it('shows the address the link will have, on the address of the installation', async () => {
      const { wrapper } = await show();

      await create(wrapper);

      expect(titles(wrapper)).toEqual(['Novo link curto']);
      expect(byId(wrapper, 'short-link-address').text()).toBe(
        'Endereço do link: links.exemplo.com/novo'
      );
    });

    it('opens the new link ready to be shared, with its QR code', async () => {
      const { wrapper } = await show();
      await create(wrapper);
      ShortLinksAPI.get.mockResolvedValue(listed([fresh, aLink(), other]));

      await submit(wrapper);

      expect(ShortLinksAPI.create).toHaveBeenCalledTimes(1);
      expect(ShortLinksAPI.create).toHaveBeenCalledWith(
        expect.objectContaining({
          destination_url: 'https://www.exemplo.com/nova',
          slug: 'novo',
        })
      );
      expect(titles(wrapper)).toEqual(['Link criado']);
      expect(byId(wrapper, 'short-link-share-url').text()).toBe(
        'links.exemplo.com/novo'
      );
      expect(QRCode.toDataURL).toHaveBeenCalledWith(
        'https://links.exemplo.com/novo',
        expect.any(Object)
      );
      expect(byId(wrapper, 'short-link-qr').attributes('src')).toBe(IMAGE);
      // The window of the link says it: no notice on top of it.
      expect(alert).not.toHaveBeenCalled();
      expect(asked()).toHaveLength(2);
      expect(asked().at(-1)).toEqual({ sort: 'recent', page: 1 });
      expect(labels(wrapper)).toEqual([
        'links.exemplo.com/novo',
        'Promoção de inverno',
        'Outro link',
      ]);
    });

    it('shows the first page, where the new link is', async () => {
      ShortLinksAPI.get.mockResolvedValue(
        listed(many(25), { count: 60, total: 60 })
      );
      const { wrapper } = await show();
      await nextPage(wrapper);
      await create(wrapper);

      await submit(wrapper);

      expect(asked().map(({ page }) => page)).toEqual([1, 2, 1]);
      expect(titles(wrapper)).toEqual(['Link criado']);
    });

    it('keeps the form open when the link is refused', async () => {
      ShortLinksAPI.create.mockRejectedValue(
        refusal({
          message: 'Este final já está em uso.',
          attributes: ['slug'],
        })
      );
      const { wrapper } = await show();
      await create(wrapper);

      await submit(wrapper);

      expect(titles(wrapper)).toEqual(['Novo link curto']);
      expect(wrapper.get('form').text()).toContain(
        'Este final já está em uso.'
      );
      expect(ShortLinksAPI.get).toHaveBeenCalledTimes(1);
      expect(alert).not.toHaveBeenCalled();
    });
  });

  describe('editing a link', () => {
    const renamed = aLink({ title: 'Promoção de verão' });

    it('saves the change and shows the list again', async () => {
      ShortLinksAPI.update.mockResolvedValue({ data: { payload: renamed } });
      const { wrapper } = await show();

      await choose(wrapper, 0, 'edit');

      expect(titles(wrapper)).toEqual(['Editar link']);
      expect(field(wrapper, 'short-link-name').element.value).toBe(
        'Promoção de inverno'
      );

      await field(wrapper, 'short-link-name').setValue('Promoção de verão');
      ShortLinksAPI.get.mockResolvedValue(listed([renamed, other]));
      await submit(wrapper);

      expect(ShortLinksAPI.update).toHaveBeenCalledTimes(1);
      expect(ShortLinksAPI.update).toHaveBeenCalledWith(
        5,
        expect.objectContaining({ title: 'Promoção de verão' })
      );
      expect(alert).toHaveBeenCalledTimes(1);
      expect(alert).toHaveBeenCalledWith('Link salvo.');
      expect(titles(wrapper)).toEqual([]);
      expect(asked()).toHaveLength(2);
      expect(labels(wrapper)).toEqual(['Promoção de verão', 'Outro link']);
    });

    it('stays on the page where the link is', async () => {
      ShortLinksAPI.get.mockResolvedValue(
        listed(many(25), { count: 60, total: 60 })
      );
      const { wrapper } = await show();
      await nextPage(wrapper);

      await choose(wrapper, 3, 'edit');
      await field(wrapper, 'short-link-name').setValue('Outro nome');
      await submit(wrapper);

      expect(ShortLinksAPI.update).toHaveBeenCalledWith(
        4,
        expect.objectContaining({ title: 'Outro nome' })
      );
      expect(asked().map(({ page }) => page)).toEqual([1, 2, 2]);
    });
  });

  describe('the address of the screen', () => {
    it('loads nothing while the address is of another screen', async () => {
      const { router } = await show();

      await router.push(REPORT_PATH);
      await flushPromises();

      expect(ShortLinksAPI.get).toHaveBeenCalledTimes(1);
    });

    it('loads the links of the other account when the account changes', async () => {
      const { wrapper, router } = await show();
      ShortLinksAPI.get.mockResolvedValue(listed([other]));

      await router.push('/app/accounts/2/short-links');
      await flushPromises();

      expect(asked()).toEqual([
        { sort: 'recent', page: 1 },
        { sort: 'recent', page: 1 },
      ]);
      expect(labels(wrapper)).toEqual(['Outro link']);
    });
  });

  it('is written in English too', async () => {
    const { wrapper } = await show({
      path: `${LIST_PATH}?campaign=winter`,
      locale: 'en',
    });

    expect(wrapper.get('h1').text()).toBe('Short links');
    expect(byId(wrapper, 'new-short-link').text()).toBe('New link');
    expect(tabs(wrapper).map(found => found.text())).toEqual([
      'All',
      'Active',
      'Turned off',
      'Expired',
      'Limit reached',
    ]);
    expect(search(wrapper).attributes('placeholder')).toBe(
      'Search by name, ending or destination'
    );
    expect(
      wrapper
        .get('[data-testid="short-links-sort"] select')
        .attributes('aria-label')
    ).toBe('Order of the list');
    expect(byId(wrapper, 'short-links-campaign').get('span').text()).toBe(
      'Campaign: winter'
    );
    expect(byId(wrapper, 'short-links-campaign-clear').text()).toBe(
      'See the links of every campaign'
    );

    await choose(wrapper, 0, 'delete');

    expect(byId(wrapper, 'dialog-title').text()).toBe('Delete this link?');
    expect(byId(wrapper, 'short-link-delete-text').text()).toBe(
      'The link links.exemplo.com/promo stops opening and its clicks leave the report. This cannot be undone.'
    );
  });
});

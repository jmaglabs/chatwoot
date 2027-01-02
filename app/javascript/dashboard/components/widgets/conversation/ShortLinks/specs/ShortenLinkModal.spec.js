import { enableAutoUnmount, flushPromises, mount } from '@vue/test-utils';
import ShortLinksAPI from 'dashboard/api/shortLinks';
import {
  DialogStub,
  LINKS_BASE,
  aLink,
  allById,
  box,
  byId,
  field,
  pending,
  refusal,
  speak,
} from 'dashboard/routes/dashboard/shortLinks/specs/helpers';
import ShortenLinkModal from '../ShortenLinkModal.vue';

const alert = vi.hoisted(() => vi.fn());

vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/api/shortLinks', () => ({
  default: { get: vi.fn(), create: vi.fn() },
}));

enableAutoUnmount(afterEach);

const DESTINATION = 'https://www.exemplo.com/pagina';
const REQUIRED = 'Informe o endereço que o link deve abrir.';

const found = (payload, total = payload.length) => ({
  data: { payload, meta: { total } },
});
const created = (changes = {}) => ({ data: { payload: aLink(changes) } });
const numbered = count =>
  Array.from({ length: count }, (_, index) =>
    aLink({
      id: index + 1,
      slug: `link-${index + 1}`,
      short_url: `${LINKS_BASE}/link-${index + 1}`,
      title: `Link ${index + 1}`,
    })
  );

const show = async (locale = 'pt_BR', attrs = {}) => {
  speak(locale);
  const wrapper = mount(ShortenLinkModal, {
    attrs,
    global: { stubs: { Dialog: DialogStub } },
  });
  wrapper.vm.open();
  await flushPromises();
  return wrapper;
};

const submit = async wrapper => {
  await wrapper.get('form').trigger('submit');
  await flushPromises();
};

const options = wrapper =>
  allById(wrapper, 'shorten-link-option').map(option =>
    option.findAll('span span').map(text => text.text())
  );

describe('ShortenLinkModal', () => {
  beforeEach(() => {
    ShortLinksAPI.get.mockResolvedValue(found([aLink()]));
    ShortLinksAPI.create.mockResolvedValue(created());
  });

  afterEach(() => {
    vi.useRealTimers();
  });

  it('asks for the destination and offers the active links already made', async () => {
    ShortLinksAPI.get.mockResolvedValue(
      found([
        aLink(),
        aLink({
          id: 6,
          slug: 'sem-nome',
          short_url: `${LINKS_BASE}/sem-nome`,
          title: null,
        }),
      ])
    );
    const wrapper = await show();

    expect(byId(wrapper, 'dialog-title').text()).toBe('Encurtar link');
    expect(byId(wrapper, 'shorten-link-submit').text()).toBe(
      'Encurtar e inserir'
    );
    expect(byId(wrapper, 'shorten-link-cancel').text()).toBe('Cancelar');
    expect(box(wrapper, 'shorten-link-destination').text()).toContain(
      'Endereço de destino'
    );
    expect(box(wrapper, 'shorten-link-name').text()).toContain(
      'Nome (opcional)'
    );

    expect(ShortLinksAPI.get).toHaveBeenCalledTimes(1);
    const asked = ShortLinksAPI.get.mock.calls[0][0];
    expect(asked.state).toBe('on');
    expect(asked.q).toBeUndefined();
    expect(asked.signal).toBeInstanceOf(AbortSignal);

    expect(byId(wrapper, 'shorten-link-existing').text()).toContain(
      'Ou use um link já criado'
    );
    expect(options(wrapper)).toEqual([
      ['Promoção de inverno', 'links.exemplo.com/promo'],
      ['sem-nome', 'links.exemplo.com/sem-nome'],
    ]);
  });

  it('offers the five most recent links', async () => {
    ShortLinksAPI.get.mockResolvedValue(found(numbered(7)));
    const wrapper = await show();

    expect(options(wrapper).map(([name]) => name)).toEqual([
      'Link 1',
      'Link 2',
      'Link 3',
      'Link 4',
      'Link 5',
    ]);
  });

  it('shows only the form while the account has no active link', async () => {
    ShortLinksAPI.get.mockResolvedValue(found([]));
    const wrapper = await show();

    expect(byId(wrapper, 'shorten-link').exists()).toBe(true);
    expect(byId(wrapper, 'shorten-link-existing').exists()).toBe(false);
  });

  it('asks for the destination only after a try without it', async () => {
    const wrapper = await show();
    expect(wrapper.text()).not.toContain(REQUIRED);
    expect(field(wrapper, 'shorten-link-destination').classes()).not.toContain(
      'error'
    );

    await field(wrapper, 'shorten-link-destination').setValue('   ');
    expect(wrapper.text()).not.toContain(REQUIRED);

    await submit(wrapper);

    expect(box(wrapper, 'shorten-link-destination').text()).toContain(REQUIRED);
    expect(field(wrapper, 'shorten-link-destination').classes()).toContain(
      'error'
    );
    expect(ShortLinksAPI.create).not.toHaveBeenCalled();
    expect(wrapper.emitted('insert')).toBeUndefined();
    expect(byId(wrapper, 'dialog').exists()).toBe(true);

    await field(wrapper, 'shorten-link-destination').setValue(DESTINATION);
    expect(wrapper.text()).not.toContain(REQUIRED);
    expect(field(wrapper, 'shorten-link-destination').classes()).not.toContain(
      'error'
    );
  });

  it('creates the link and puts its address in the message', async () => {
    ShortLinksAPI.create.mockResolvedValue(
      created({ slug: 'a1b2c3d', short_url: `${LINKS_BASE}/a1b2c3d` })
    );
    const wrapper = await show();

    await field(wrapper, 'shorten-link-destination').setValue(
      `  ${DESTINATION} `
    );
    await field(wrapper, 'shorten-link-name').setValue(' Promoção ');
    await submit(wrapper);

    expect(ShortLinksAPI.create).toHaveBeenCalledTimes(1);
    expect(ShortLinksAPI.create).toHaveBeenCalledWith({
      destination_url: DESTINATION,
      title: 'Promoção',
    });
    expect(wrapper.emitted('insert')).toEqual([[`${LINKS_BASE}/a1b2c3d`]]);
    expect(byId(wrapper, 'dialog').exists()).toBe(false);
    expect(alert).toHaveBeenCalledTimes(1);
    expect(alert).toHaveBeenCalledWith('Link curto inserido na mensagem.');
  });

  it('shows under the address why the server refused it and keeps what was typed', async () => {
    const message = 'Endereço de destino precisa começar com http ou https.';
    ShortLinksAPI.create.mockRejectedValue(
      refusal({ message, attributes: ['destination_url'] })
    );
    const wrapper = await show();

    await field(wrapper, 'shorten-link-destination').setValue('ftp://exemplo');
    await submit(wrapper);

    expect(box(wrapper, 'shorten-link-destination').text()).toContain(message);
    expect(field(wrapper, 'shorten-link-destination').classes()).toContain(
      'error'
    );
    expect(byId(wrapper, 'shorten-link-error').exists()).toBe(false);
    expect(byId(wrapper, 'dialog').exists()).toBe(true);
    expect(wrapper.emitted('insert')).toBeUndefined();
    expect(alert).not.toHaveBeenCalled();
    expect(field(wrapper, 'shorten-link-destination').element.value).toBe(
      'ftp://exemplo'
    );
    expect(byId(wrapper, 'shorten-link-submit').attributes('disabled')).toBe(
      undefined
    );

    await field(wrapper, 'shorten-link-destination').setValue(DESTINATION);
    expect(wrapper.text()).not.toContain(message);
    expect(field(wrapper, 'shorten-link-destination').classes()).not.toContain(
      'error'
    );
  });

  it('shows apart a refusal that is not about the address', async () => {
    const message = 'Esta conta chegou ao limite de 5.000 links.';
    ShortLinksAPI.create.mockRejectedValue(
      refusal({ message, attributes: ['base'] })
    );
    const wrapper = await show();

    await field(wrapper, 'shorten-link-destination').setValue(DESTINATION);
    await submit(wrapper);

    const error = byId(wrapper, 'shorten-link-error');
    expect(error.text()).toBe(message);
    expect(error.attributes('role')).toBe('alert');
    expect(box(wrapper, 'shorten-link-destination').text()).not.toContain(
      message
    );
    expect(field(wrapper, 'shorten-link-destination').classes()).not.toContain(
      'error'
    );
    expect(byId(wrapper, 'dialog').exists()).toBe(true);
    expect(wrapper.emitted('insert')).toBeUndefined();

    await field(wrapper, 'shorten-link-destination').setValue(
      `${DESTINATION}/outra`
    );
    expect(byId(wrapper, 'shorten-link-error').exists()).toBe(false);
  });

  it('explains a failure without an answer and lets the person try again', async () => {
    ShortLinksAPI.create.mockRejectedValueOnce(new Error('network'));
    const wrapper = await show();

    await field(wrapper, 'shorten-link-destination').setValue(DESTINATION);
    await submit(wrapper);

    expect(byId(wrapper, 'shorten-link-error').text()).toBe(
      'Não foi possível encurtar o link. Tente de novo.'
    );
    expect(wrapper.emitted('insert')).toBeUndefined();

    await submit(wrapper);

    expect(ShortLinksAPI.create).toHaveBeenCalledTimes(2);
    expect(wrapper.emitted('insert')).toEqual([[`${LINKS_BASE}/promo`]]);
    expect(byId(wrapper, 'dialog').exists()).toBe(false);
  });

  it('has one button per line on phones, so the long label is read whole', async () => {
    const wrapper = await show();
    const send = byId(wrapper, 'shorten-link-submit');
    const footer = send.element.parentElement;

    expect(footer.className).toContain('flex-col-reverse');
    expect(footer.className).toContain('sm:flex-row');
    expect([...footer.children].map(child => child.textContent.trim())).toEqual(
      ['Cancelar', 'Encurtar e inserir']
    );
    expect(send.attributes('type')).toBe('submit');
    expect(byId(wrapper, 'shorten-link-cancel').attributes('type')).toBe(
      'button'
    );
  });

  it('does not create the link twice while the first answer is on its way', async () => {
    const request = pending();
    ShortLinksAPI.create.mockReturnValue(request.promise);
    const wrapper = await show();

    await field(wrapper, 'shorten-link-destination').setValue(DESTINATION);
    await wrapper.get('form').trigger('submit');
    await wrapper.get('form').trigger('submit');

    expect(ShortLinksAPI.create).toHaveBeenCalledTimes(1);
    expect(byId(wrapper, 'shorten-link-submit').attributes('disabled')).toBe(
      ''
    );

    request.answer(created());
    await flushPromises();

    expect(wrapper.emitted('insert')).toHaveLength(1);
  });

  it('puts a link already made in the message without creating another', async () => {
    const wrapper = await show();
    const use = byId(wrapper, 'shorten-link-use');

    expect(use.text()).toBe('Inserir');
    expect(use.attributes('aria-label')).toBe(
      'Inserir o link links.exemplo.com/promo na mensagem'
    );
    expect(use.attributes('type')).toBe('button');

    await use.trigger('click');

    expect(ShortLinksAPI.create).not.toHaveBeenCalled();
    expect(wrapper.emitted('insert')).toEqual([[`${LINKS_BASE}/promo`]]);
    expect(byId(wrapper, 'dialog').exists()).toBe(false);
    expect(alert).toHaveBeenCalledWith('Link curto inserido na mensagem.');
  });

  it('closes before handing the link over, so the message takes the cursor back', async () => {
    const openAtInsert = [];
    const wrapper = await show('pt_BR', {
      onInsert: () =>
        openAtInsert.push(wrapper.findComponent(DialogStub).vm.isOpen),
    });

    await byId(wrapper, 'shorten-link-use').trigger('click');

    expect(openAtInsert).toEqual([false]);

    wrapper.vm.open();
    await flushPromises();
    await field(wrapper, 'shorten-link-destination').setValue(DESTINATION);
    await submit(wrapper);

    expect(openAtInsert).toEqual([false, false]);
  });

  it('searches the active links a moment after the person stops typing', async () => {
    vi.useFakeTimers();
    const wrapper = await show();
    ShortLinksAPI.get.mockResolvedValue(found([], 1));

    const search = field(wrapper, 'shorten-link-search');
    expect(search.attributes('aria-label')).toBe('Buscar link ativo');
    await search.setValue('  inverno ');
    await vi.advanceTimersByTimeAsync(299);
    expect(ShortLinksAPI.get).toHaveBeenCalledTimes(1);

    await vi.advanceTimersByTimeAsync(1);
    await flushPromises();

    expect(ShortLinksAPI.get).toHaveBeenCalledTimes(2);
    expect(ShortLinksAPI.get.mock.calls[1][0].q).toBe('inverno');
    expect(ShortLinksAPI.get.mock.calls[1][0].state).toBe('on');
    expect(options(wrapper)).toEqual([]);
    expect(byId(wrapper, 'shorten-link-existing').text()).toContain(
      'Nenhum link ativo encontrado.'
    );
    // The search stays, so the person can look for another one.
    expect(field(wrapper, 'shorten-link-search').element.value).toBe(
      '  inverno '
    );
  });

  it('does not send the form when Enter is pressed in the search', async () => {
    const wrapper = await show();
    const enter = new KeyboardEvent('keydown', {
      key: 'Enter',
      bubbles: true,
      cancelable: true,
    });

    field(wrapper, 'shorten-link-search').element.dispatchEvent(enter);
    await flushPromises();

    expect(enter.defaultPrevented).toBe(true);
    expect(ShortLinksAPI.create).not.toHaveBeenCalled();
  });

  it('still creates a link when the ones already made could not be loaded', async () => {
    ShortLinksAPI.get.mockRejectedValue(new Error('network'));
    const wrapper = await show();

    const existing = byId(wrapper, 'shorten-link-existing');
    expect(existing.get('[role="alert"]').text()).toBe(
      'Não foi possível carregar os links.'
    );
    expect(options(wrapper)).toEqual([]);

    await field(wrapper, 'shorten-link-destination').setValue(DESTINATION);
    await submit(wrapper);

    expect(wrapper.emitted('insert')).toEqual([[`${LINKS_BASE}/promo`]]);
  });

  it('starts clean and loads the links again each time it opens', async () => {
    ShortLinksAPI.create.mockRejectedValue(new Error('network'));
    const wrapper = await show();

    await field(wrapper, 'shorten-link-destination').setValue(DESTINATION);
    await field(wrapper, 'shorten-link-name').setValue('Promoção');
    await submit(wrapper);
    expect(byId(wrapper, 'shorten-link-error').exists()).toBe(true);
    await byId(wrapper, 'shorten-link-cancel').trigger('click');
    expect(byId(wrapper, 'dialog').exists()).toBe(false);

    ShortLinksAPI.get.mockResolvedValue(found(numbered(2)));
    wrapper.vm.open();
    await flushPromises();

    expect(field(wrapper, 'shorten-link-destination').element.value).toBe('');
    expect(field(wrapper, 'shorten-link-name').element.value).toBe('');
    expect(byId(wrapper, 'shorten-link-error').exists()).toBe(false);
    expect(wrapper.text()).not.toContain(REQUIRED);
    expect(ShortLinksAPI.get).toHaveBeenCalledTimes(2);
    expect(options(wrapper).map(([name]) => name)).toEqual([
      'Link 1',
      'Link 2',
    ]);
  });

  it('stops waiting for the links when it is closed', async () => {
    const request = pending();
    ShortLinksAPI.get.mockReturnValue(request.promise);
    const wrapper = await show();
    const { signal } = ShortLinksAPI.get.mock.calls[0][0];
    expect(signal.aborted).toBe(false);

    await byId(wrapper, 'shorten-link-cancel').trigger('click');
    expect(signal.aborted).toBe(true);

    request.fail(
      Object.assign(new Error('canceled'), { name: 'CanceledError' })
    );
    ShortLinksAPI.get.mockResolvedValue(found([aLink()]));
    wrapper.vm.open();
    await flushPromises();

    expect(
      byId(wrapper, 'shorten-link-existing').find('[role="alert"]').exists()
    ).toBe(false);
    expect(options(wrapper)).toHaveLength(1);
  });

  it('has its texts in English', async () => {
    const wrapper = await show('en');

    expect(byId(wrapper, 'dialog-title').text()).toBe('Shorten link');
    expect(byId(wrapper, 'shorten-link-submit').text()).toBe(
      'Shorten and insert'
    );
    expect(byId(wrapper, 'shorten-link-cancel').text()).toBe('Cancel');
    expect(byId(wrapper, 'shorten-link-use').attributes('aria-label')).toBe(
      'Insert the link links.exemplo.com/promo in the message'
    );

    await submit(wrapper);
    expect(box(wrapper, 'shorten-link-destination').text()).toContain(
      'Enter the address the link should open.'
    );
  });
});

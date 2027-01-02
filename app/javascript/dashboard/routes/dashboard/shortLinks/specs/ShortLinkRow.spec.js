import { enableAutoUnmount, flushPromises, mount } from '@vue/test-utils';
import ShortLinkRow from '../components/ShortLinkRow.vue';
import {
  aLink,
  byId,
  linksRouter,
  linksStore,
  RowMenuStub,
  speak,
} from './helpers';

enableAutoUnmount(afterEach);

const show = async (
  changes = {},
  { isBusy = false, locale = 'pt_BR' } = {}
) => {
  speak(locale);
  const router = await linksRouter();
  const wrapper = mount(ShortLinkRow, {
    props: { link: aLink(changes), isBusy },
    global: {
      plugins: [router, linksStore()],
      stubs: { RowMenu: RowMenuStub },
    },
  });
  return { wrapper, router };
};

const menu = wrapper => wrapper.findAll('[data-menu]');
const choose = (wrapper, key) =>
  wrapper.get(`[data-menu="${key}"]`).trigger('click');
// Unix seconds of a date and time of the device, as the API sends.
const at = local => new Date(local).getTime() / 1000;

describe('ShortLinkRow', () => {
  it('shows the name, the state, the address and where the link takes', async () => {
    const { wrapper } = await show();

    expect(byId(wrapper, 'short-link').attributes('data-state')).toBe('on');
    expect(byId(wrapper, 'short-link-label').text()).toBe(
      'Promoção de inverno'
    );
    expect(byId(wrapper, 'short-link-state').text()).toBe('Ativo');
    expect(byId(wrapper, 'short-link-url').text()).toBe(
      'links.exemplo.com/promo'
    );

    const destination = byId(wrapper, 'short-link-destination');
    expect(destination.text()).toBe('https://www.exemplo.com/pagina');
    expect(destination.attributes()).toMatchObject({
      href: 'https://www.exemplo.com/pagina',
      target: '_blank',
      rel: 'noopener noreferrer nofollow',
    });
    expect(destination.element.parentElement.textContent).toBe(
      'Abre: https://www.exemplo.com/pagina'
    );
  });

  it('goes by its address when it has no name', async () => {
    const { wrapper } = await show({ title: null });

    expect(byId(wrapper, 'short-link-label').text()).toBe(
      'links.exemplo.com/promo'
    );
    expect(byId(wrapper, 'short-link-url').exists()).toBe(false);
    expect(byId(wrapper, 'row-menu').attributes('aria-label')).toBe(
      'Ações de promo'
    );
  });

  it.each([
    [0, '0 cliques'],
    [1, '1 clique'],
    [2, '2 cliques'],
    [1234, '1.234 cliques'],
  ])('counts %i as "%s" and leads to the clicks', async (count, text) => {
    const { wrapper } = await show({ clicks_count: count });

    const clicks = byId(wrapper, 'short-link-clicks');
    expect(clicks.text()).toBe(text);
    expect(clicks.attributes('href')).toBe(
      '/app/accounts/1/short-links/report?short_link_id=5'
    );
  });

  it.each([
    [0, 1, '0 de 1 clique'],
    [1, 100, '1 de 100 cliques'],
    [1234, 5000, '1.234 de 5.000 cliques'],
  ])('counts %i of a limit of %i as "%s"', async (count, max, text) => {
    const { wrapper } = await show({ clicks_count: count, max_clicks: max });

    const clicks = byId(wrapper, 'short-link-clicks');
    expect(clicks.text()).toBe(text);
    expect(clicks.classes()).toContain('text-n-slate-12');
    expect(clicks.classes()).not.toContain('text-n-amber-11');
    expect(byId(wrapper, 'short-link-state').text()).toBe('Ativo');
  });

  it('tells when the link reached its limit of clicks', async () => {
    const { wrapper } = await show({
      state: 'limit_reached',
      clicks_count: 100,
      max_clicks: 100,
    });

    expect(byId(wrapper, 'short-link').attributes('data-state')).toBe(
      'limit_reached'
    );
    const state = byId(wrapper, 'short-link-state');
    expect(state.text()).toBe('Limite atingido');
    expect(state.classes()).toContain('text-n-amber-11');
    const clicks = byId(wrapper, 'short-link-clicks');
    expect(clicks.text()).toBe('100 de 100 cliques');
    expect(clicks.classes()).toContain('text-n-amber-11');
    expect(clicks.classes()).not.toContain('text-n-slate-12');
    expect(clicks.attributes('href')).toBe(
      '/app/accounts/1/short-links/report?short_link_id=5'
    );
    // It is not turned off: the person can raise the limit, or turn it off.
    expect(menu(wrapper).map(item => item.attributes('data-menu'))).toEqual([
      'clicks',
      'edit',
      'off',
      'delete',
    ]);
  });

  it('keeps the count against the limit in a link turned off or expired', async () => {
    const { wrapper } = await show({
      active: false,
      state: 'off',
      clicks_count: 7,
      max_clicks: 7,
    });

    expect(byId(wrapper, 'short-link-state').text()).toBe('Desativado');
    const clicks = byId(wrapper, 'short-link-clicks');
    expect(clicks.text()).toBe('7 de 7 cliques');
    expect(clicks.classes()).not.toContain('text-n-amber-11');
  });

  it('shows no last click, validity or campaign when there is none', async () => {
    const { wrapper } = await show();

    expect(wrapper.text()).not.toContain('Último clique:');
    expect(byId(wrapper, 'short-link-expiry').exists()).toBe(false);
    expect(byId(wrapper, 'short-link-campaign').exists()).toBe(false);
  });

  it('tells how long ago the last click was', async () => {
    const threeHoursAgo = Math.floor(Date.now() / 1000) - 3 * 3600;
    const { wrapper } = await show({
      clicks_count: 2,
      last_clicked_at: threeHoursAgo,
    });

    const ago = new Intl.RelativeTimeFormat('pt-BR', {
      style: 'short',
      numeric: 'always',
    }).format(-3, 'hour');
    expect(wrapper.text()).toContain(`Último clique: ${ago}`);
  });

  it('tells until when the link is valid', async () => {
    const { wrapper } = await show({ expires_at: at('2099-01-01T10:00') });

    const expiry = byId(wrapper, 'short-link-expiry');
    expect(expiry.text()).toMatch(/^Vale até 01\/01\/2099,? 10:00$/);
    expect(expiry.classes()).not.toContain('text-n-amber-11');
    expect(byId(wrapper, 'short-link-state').text()).toBe('Ativo');
  });

  it('tells when the link expired', async () => {
    const { wrapper } = await show({
      state: 'expired',
      expires_at: at('2020-01-01T10:00'),
    });

    expect(byId(wrapper, 'short-link').attributes('data-state')).toBe(
      'expired'
    );
    expect(byId(wrapper, 'short-link-state').text()).toBe('Expirado');
    const expiry = byId(wrapper, 'short-link-expiry');
    expect(expiry.text()).toMatch(/^Expirou em 01\/01\/2020,? 10:00$/);
    expect(expiry.classes()).toContain('text-n-amber-11');
    // Expired is not turned off: the person can still turn it off.
    expect(menu(wrapper).map(item => item.attributes('data-menu'))).toEqual([
      'clicks',
      'edit',
      'off',
      'delete',
    ]);
  });

  it('shows a link that was turned off, with the way to turn it on', async () => {
    const { wrapper } = await show({ active: false, state: 'off' });

    expect(byId(wrapper, 'short-link').attributes('data-state')).toBe('off');
    expect(byId(wrapper, 'short-link-state').text()).toBe('Desativado');
    expect(menu(wrapper).map(item => item.text())).toEqual([
      'Ver cliques',
      'Editar',
      'Ativar',
      'Apagar',
    ]);
  });

  it('leads to the links of its campaign', async () => {
    const { wrapper } = await show({ utm_campaign: 'inverno' });

    const campaign = byId(wrapper, 'short-link-campaign');
    expect(campaign.text()).toBe('Campanha: inverno');
    expect(campaign.attributes('href')).toBe(
      '/app/accounts/1/short-links?campaign=inverno'
    );
    expect(campaign.attributes('aria-label')).toBe(
      'Ver os links da campanha inverno'
    );
  });

  it('asks to copy the link', async () => {
    const { wrapper } = await show();

    const copy = byId(wrapper, 'short-link-copy');
    expect(copy.text()).toBe('Copiar');
    expect(copy.attributes('aria-label')).toBe(
      'Copiar o link links.exemplo.com/promo'
    );
    expect(copy.attributes('type')).toBe('button');
    await copy.trigger('click');

    expect(wrapper.emitted('copy')).toHaveLength(1);
    expect(wrapper.emitted('share')).toBeUndefined();
  });

  it('asks to show the QR code of the link', async () => {
    const { wrapper } = await show();

    const share = byId(wrapper, 'short-link-share-open');
    expect(share.text()).toBe('QR code');
    expect(share.attributes('type')).toBe('button');
    await share.trigger('click');

    expect(wrapper.emitted('share')).toHaveLength(1);
    expect(wrapper.emitted('copy')).toBeUndefined();
  });

  it('keeps the other actions in a menu named after the link', async () => {
    const { wrapper } = await show();

    expect(byId(wrapper, 'row-menu').attributes('aria-label')).toBe(
      'Ações de Promoção de inverno'
    );
    expect(menu(wrapper).map(item => item.text())).toEqual([
      'Ver cliques',
      'Editar',
      'Desativar',
      'Apagar',
    ]);
    expect(
      menu(wrapper)
        .filter(item => item.attributes('data-danger') === '')
        .map(item => item.attributes('data-menu'))
    ).toEqual(['delete']);
    expect(menu(wrapper).every(item => !item.element.disabled)).toBe(true);
  });

  it('asks to edit the link from the menu', async () => {
    const { wrapper } = await show();

    await choose(wrapper, 'edit');

    expect(wrapper.emitted()).toMatchObject({ edit: [[]] });
    expect(wrapper.emitted('turn')).toBeUndefined();
    expect(wrapper.emitted('delete')).toBeUndefined();
  });

  it('asks to turn off a link that is on', async () => {
    const { wrapper } = await show();

    await choose(wrapper, 'off');

    expect(wrapper.emitted('turn')).toEqual([[false]]);
  });

  it('asks to turn on a link that is off', async () => {
    const { wrapper } = await show({ active: false, state: 'off' });

    await choose(wrapper, 'on');

    expect(wrapper.emitted('turn')).toEqual([[true]]);
  });

  it('asks to delete the link from the menu', async () => {
    const { wrapper } = await show();

    await choose(wrapper, 'delete');

    expect(wrapper.emitted('delete')).toHaveLength(1);
    expect(wrapper.emitted('edit')).toBeUndefined();
    expect(wrapper.emitted('turn')).toBeUndefined();
  });

  it('opens the clicks of the link from the menu', async () => {
    const { wrapper, router } = await show();

    await choose(wrapper, 'clicks');
    await flushPromises();

    expect(router.currentRoute.value.name).toBe('short_links_report');
    expect(router.currentRoute.value.params).toEqual({ accountId: '1' });
    expect(router.currentRoute.value.query).toEqual({ short_link_id: '5' });
    expect(wrapper.emitted('edit')).toBeUndefined();
    expect(wrapper.emitted('turn')).toBeUndefined();
    expect(wrapper.emitted('delete')).toBeUndefined();
  });

  it('holds the menu while the link is being changed', async () => {
    const { wrapper } = await show({}, { isBusy: true });

    expect(menu(wrapper)).toHaveLength(4);
    expect(menu(wrapper).every(item => item.element.disabled)).toBe(true);
    // Copying and the QR code change nothing: they stay.
    expect(byId(wrapper, 'short-link-copy').element.disabled).toBe(false);
    expect(byId(wrapper, 'short-link-share-open').element.disabled).toBe(false);
  });

  it('is written in English too', async () => {
    const { wrapper } = await show(
      {
        clicks_count: 1234,
        utm_campaign: 'winter',
        expires_at: at('2099-01-01T10:00'),
      },
      { locale: 'en' }
    );

    expect(byId(wrapper, 'short-link-state').text()).toBe('Active');
    expect(byId(wrapper, 'short-link-clicks').text()).toBe('1,234 clicks');
    expect(
      byId(wrapper, 'short-link-destination').element.parentElement.textContent
    ).toBe('Opens: https://www.exemplo.com/pagina');
    expect(byId(wrapper, 'short-link-expiry').text()).toMatch(
      /^Valid until 01\/01\/2099,? 10:00(\s?AM)?$/
    );
    expect(byId(wrapper, 'short-link-campaign').text()).toBe(
      'Campaign: winter'
    );
    expect(byId(wrapper, 'short-link-campaign').attributes('aria-label')).toBe(
      'See the links of the campaign winter'
    );
    expect(byId(wrapper, 'short-link-copy').attributes('aria-label')).toBe(
      'Copy the link links.exemplo.com/promo'
    );
    expect(byId(wrapper, 'row-menu').attributes('aria-label')).toBe(
      'Actions for Promoção de inverno'
    );
    expect(menu(wrapper).map(item => item.text())).toEqual([
      'See clicks',
      'Edit',
      'Turn off',
      'Delete',
    ]);
  });

  it('tells the limit of clicks in English too', async () => {
    const { wrapper } = await show(
      { state: 'limit_reached', clicks_count: 5000, max_clicks: 5000 },
      { locale: 'en' }
    );

    expect(byId(wrapper, 'short-link-state').text()).toBe('Limit reached');
    expect(byId(wrapper, 'short-link-clicks').text()).toBe(
      '5,000 of 5,000 clicks'
    );

    const { wrapper: single } = await show(
      { clicks_count: 0, max_clicks: 1 },
      { locale: 'en' }
    );

    expect(byId(single, 'short-link-clicks').text()).toBe('0 of 1 click');
  });
});

import { flushPromises } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import GoogleBusinessAPI from 'dashboard/api/googleBusiness';
import { mountSocialPage, useDialogs } from '../../social/specs/support';
import GoogleDetailsPage from '../GoogleDetailsPage.vue';
import { useStores } from './profilePages';

withFullI18n('pt_BR');
useDialogs();
const alert = vi.hoisted(() => vi.fn());
// The tabs have their own spec.
vi.mock('dashboard/components-next/screenTabs/ScreenTabs.vue', () => ({
  default: { props: ['group'], template: '<nav />' },
}));
vi.mock('dashboard/composables', async importOriginal => ({
  ...(await importOriginal()),
  useAlert: alert,
}));

const WEEK = [
  { day: 'monday', opens: '09:00', closes: '12:00' },
  { day: 'monday', opens: '13:00', closes: '18:00' },
  { day: 'friday', opens: '20:00', closes: '02:00' },
  { day: 'saturday', opens: '00:00', closes: '00:00' },
];
const details = (over = {}) => ({
  data: {
    title: 'Loja Centro',
    phones: ['(11) 3333-4444'],
    website: 'https://loja.example/',
    description: 'Uma loja.',
    status: 'open',
    hours: WEEK,
    special_hours: [
      { date: '2027-01-01', closed: true, opens: null, closes: null },
    ],
    version: 'v1',
    hours_editable: true,
    verified: true,
    pending: false,
    changed_by_google: false,
    address: 'Rua Exemplo, 1',
    category: 'Loja de roupas',
    maps_url: 'https://maps.example/1',
    review_url: null,
    ...over,
  },
});

let page;
const open = async over => {
  GoogleBusinessAPI.getDetails.mockResolvedValue(details(over));
  page = await mountSocialPage(GoogleDetailsPage, 'google_business_details');
};
const dialog = () => page.wrapper.find('dialog[open]');
const day = index => page.allByTest('week-day')[index];
const within = (parent, test) => parent.findAll(`[data-testid="${test}"]`);
const confirm = async () => {
  await page.wrapper.find('form').trigger('submit');
  const names = page
    .byTest('changed-fields')
    .findAll('li')
    .map(item => item.text());
  await dialog().find('form').trigger('submit');
  await flushPromises();
  return names;
};
const sent = () => GoogleBusinessAPI.updateDetails.mock.lastCall[1].changes;

describe('GoogleDetailsPage', () => {
  beforeEach(() => {
    alert.mockReset();
    useStores();
    vi.spyOn(GoogleBusinessAPI, 'getDetails').mockReset();
    vi.spyOn(GoogleBusinessAPI, 'updateDetails')
      .mockReset()
      .mockResolvedValue({});
  });
  afterEach(() => page.wrapper.unmount());

  it('shows what is on Google, with nothing to save yet', async () => {
    await open();
    expect(page.wrapper.find('#google-title').element.value).toBe(
      'Loja Centro'
    );
    expect(page.wrapper.find('#google-phone-0').element.value).toBe(
      '(11) 3333-4444'
    );
    expect(within(day(0), 'opens')).toHaveLength(2);
    expect(day(1).text()).toContain('Fechada');
    expect(day(4).text()).toContain('até o dia seguinte');
    expect(day(5).text()).toContain('24 horas');
    expect(page.byTest('google-read-only').text()).toContain('Rua Exemplo, 1');
    expect(page.byTest('save-details').attributes('disabled')).toBeDefined();
    expect(page.byTest('undo-details').exists()).toBe(false);
  });

  it('sends only what changed, after showing it', async () => {
    await open();
    await page.wrapper.find('#google-title').setValue('Loja Centro Nova');
    await page.wrapper.find('#google-phone-1').setValue(' 11 5555-6666 ');
    await page.wrapper.find('#google-website').setValue('');
    expect(await confirm()).toEqual([
      'Nome da empresa',
      'Telefones',
      'Site (vai ficar em branco)',
    ]);
    expect(GoogleBusinessAPI.updateDetails).toHaveBeenCalledWith(5, {
      version: 'v1',
      changes: {
        title: 'Loja Centro Nova',
        phones: ['(11) 3333-4444', '11 5555-6666'],
        website: '',
      },
    });
    expect(alert).toHaveBeenCalledWith(
      'Enviado. O Google pode levar um tempo para mostrar.'
    );
    expect(dialog().exists()).toBe(false);
    expect(GoogleBusinessAPI.getDetails).toHaveBeenCalledTimes(2);
  });

  it('changes the hours of the week', async () => {
    await open();
    await within(day(0), 'remove-hours')[1].trigger('click');
    await day(1).find('input[type="checkbox"]').setValue(true);
    await day(5).find('input[type="checkbox"]').setValue(false);
    const closes = within(day(1), 'closes')[0];
    closes.element.value = '17:30';
    await closes.trigger('change');
    expect(await confirm()).toEqual(['Horário da semana']);
    expect(sent()).toEqual({
      hours: [
        { day: 'monday', opens: '09:00', closes: '12:00' },
        { day: 'tuesday', opens: '09:00', closes: '17:30' },
        { day: 'friday', opens: '20:00', closes: '02:00' },
      ],
    });
  });

  it('forgets a change that was undone by hand', async () => {
    await open();
    const box = () => day(4).find('input[type="checkbox"]');
    const [monday] = within(day(0), 'opens');
    monday.element.value = '08:00';
    await monday.trigger('change');
    expect(page.byTest('undo-details').exists()).toBe(true);
    monday.element.value = '09:00';
    await monday.trigger('change');
    expect(page.byTest('undo-details').exists()).toBe(false);

    await box().setValue(false);
    await page.byTest('undo-details').trigger('click');
    expect(box().element.checked).toBe(true);
    expect(page.byTest('undo-details').exists()).toBe(false);
  });

  it('adds a special date with hours', async () => {
    await open();
    await page.byTest('add-special-day').trigger('click');
    const added = () => page.allByTest('special-day')[1];
    await added().find('input[type="date"]').setValue('2026-12-31');
    await added().find('input[type="checkbox"]').setValue(false);
    expect(await confirm()).toEqual(['Datas especiais']);
    expect(sent()).toEqual({
      special_hours: [
        {
          date: '2026-12-31',
          closed: false,
          opens: '09:00',
          closes: '18:00',
        },
        { date: '2027-01-01', closed: true, opens: null, closes: null },
      ],
    });
  });

  it('keeps what was typed when Google refuses, and reads again when it is stale', async () => {
    await open();
    await page.wrapper.find('#google-title').setValue('Outro nome');
    GoogleBusinessAPI.updateDetails.mockRejectedValueOnce({
      response: { data: { message: 'Confira os telefones.' } },
    });
    await confirm();
    expect(page.byTest('google-details-error').text()).toBe(
      'Confira os telefones.'
    );
    expect(page.byTest('reload-details').exists()).toBe(false);
    expect(page.wrapper.find('#google-title').element.value).toBe('Outro nome');

    GoogleBusinessAPI.updateDetails.mockRejectedValueOnce({
      response: {
        data: { message: 'Este perfil mudou.', code: 'profile_changed' },
      },
    });
    await confirm();
    await page.byTest('reload-details').trigger('click');
    await flushPromises();
    expect(page.wrapper.find('#google-title').element.value).toBe(
      'Loja Centro'
    );
  });

  it('asks before losing a change for another profile', async () => {
    await open();
    const select = () => page.byTest('google-profile').find('select');
    await page.wrapper.find('#google-title').setValue('Outro nome');
    await select().setValue(6);
    await flushPromises();
    expect(dialog().text()).toContain('não foi enviado ao Google');
    await dialog().find('button[type="button"]').trigger('click');
    await flushPromises();
    expect(select().element.value).toBe('5');
    expect(page.wrapper.find('#google-title').element.value).toBe('Outro nome');

    await select().setValue(6);
    await flushPromises();
    await dialog().find('form').trigger('submit');
    await flushPromises();
    expect(GoogleBusinessAPI.getDetails.mock.lastCall[0]).toBe(6);
    expect(page.wrapper.find('#google-title').element.value).toBe(
      'Loja Centro'
    );
  });

  it('does not change what Google does not take', async () => {
    await open({
      verified: false,
      pending: true,
      changed_by_google: true,
      hours_editable: false,
      status: 'closed_permanently',
    });
    const text = page.wrapper.text();
    expect(text).toContain('não está verificado');
    expect(text).toContain('ainda está analisando');
    expect(text).toContain('por conta própria');
    expect(text).toContain('Fechada de vez');
    expect(page.wrapper.find('fieldset').element.disabled).toBe(true);
    expect(page.byTest('week-day').exists()).toBe(false);
    expect(page.wrapper.find('#google-status').exists()).toBe(false);
  });
});

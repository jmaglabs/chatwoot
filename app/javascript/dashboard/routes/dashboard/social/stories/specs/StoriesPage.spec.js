import { flushPromises } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import SocialPublicationsAPI from 'dashboard/api/socialPublications';
import SocialStoryRulesAPI from 'dashboard/api/socialStoryRules';
import { useAlert } from 'dashboard/composables';
import { usePolicy } from 'dashboard/composables/usePolicy';
import StoriesPage from '../StoriesPage.vue';
import { mountSocialPage, useDialogs } from '../../specs/support';

withFullI18n('pt_BR');
useDialogs();
// The tabs have their own spec.
vi.mock('dashboard/components-next/screenTabs/ScreenTabs.vue', () => ({
  default: { props: ['group'], template: '<nav />' },
}));
vi.mock('dashboard/composables');
vi.mock('dashboard/composables/usePolicy');

const NOW = Date.UTC(2026, 11, 28, 15);
const INBOXES = [
  {
    id: 3,
    name: 'Loja',
    username: 'loja',
    account: '@loja',
    label: 'Loja (@loja)',
    network: 'instagram',
  },
  {
    id: 5,
    name: 'Facebook',
    username: null,
    account: 'Loja Azul',
    label: 'Facebook (Loja Azul)',
    network: 'facebook',
  },
];
const FILE = {
  id: 9,
  name: 'praia.jpg',
  kind: 'image',
  url: 'https://files/9',
  thumbnail_url: 'https://files/9t',
};
const rule = (id, attributes = {}) => ({
  id,
  name: `Regra ${id}`,
  active: true,
  image_format: 'whole',
  mentions: [],
  weekdays: [0, 1, 2, 3, 4, 5, 6],
  times: ['09:00', '18:30'],
  next_at: Date.UTC(2026, 11, 28, 21, 30) / 1000,
  inboxes: [INBOXES[0]],
  file: null,
  collection: { id: 2, name: 'Verão', files_count: 3 },
  ...attributes,
});
const story = (id, attributes = {}) => ({
  id,
  kind: 'story',
  caption: '',
  link: '',
  image_format: 'whole',
  mentions: [],
  status: 'scheduled',
  scheduled_at: Date.UTC(2026, 11, 29, 12) / 1000,
  updated_at: NOW / 1000,
  editable: true,
  story_rule: null,
  files: [FILE],
  targets: [
    { id: 1, inbox_id: 3, status: 'waiting', ...INBOXES[0], permalink: null },
  ],
  ...attributes,
});
const stories = (payload, counts = {}, inboxes = INBOXES) => ({
  data: {
    payload,
    meta: { next_page: null, counts, inboxes, timezone: 'America/Sao_Paulo' },
  },
});

let page;
const open = async query => {
  page = await mountSocialPage(StoriesPage, 'social_stories', query);
  return page;
};
const confirm = async () => {
  await page.wrapper
    .findAll('dialog[open] button')
    .find(button => button.text() === 'Excluir')
    .trigger('click');
  await flushPromises();
};

describe('StoriesPage', () => {
  beforeEach(() => {
    vi.useFakeTimers({ toFake: ['Date'], now: NOW });
    usePolicy.mockReturnValue({ checkPermissions: () => true });
    useAlert.mockReset();
    vi.spyOn(SocialPublicationsAPI, 'get').mockReset();
    vi.spyOn(SocialStoryRulesAPI, 'get').mockReset();
    vi.spyOn(SocialStoryRulesAPI, 'update').mockReset();
    vi.spyOn(SocialStoryRulesAPI, 'delete').mockReset();
    vi.spyOn(SocialStoryRulesAPI, 'history').mockReset();
    SocialPublicationsAPI.get.mockResolvedValue(stories([], { scheduled: 2 }));
    SocialStoryRulesAPI.get.mockResolvedValue({ data: { payload: [rule(1)] } });
  });
  afterEach(() => {
    page.wrapper.unmount();
    vi.useRealTimers();
  });

  it('opens on the automatic ones, with their days, files and next time', async () => {
    await open();
    const text = page.byTest('story-rule').text();
    expect(text).toContain('Regra 1');
    expect(text).toContain('Verão: 3 arquivos');
    expect(text).toContain('Todos os dias · 09:00, 18:30');
    // 21:30 UTC in the timezone of the account.
    expect(text).toMatch(/Próximo: 28 de dez\. de 2026, 18:30/);
    expect(page.wrapper.text()).toContain('Agendados 2');
  });

  it('names the days when it is not all of them, and says what is missing', async () => {
    SocialStoryRulesAPI.get.mockResolvedValue({
      data: {
        payload: [
          rule(1, {
            weekdays: [1, 5],
            collection: null,
            inboxes: [],
            active: false,
            next_at: null,
          }),
        ],
      },
    });
    await open();
    const text = page.byTest('story-rule').text();
    expect(text).toContain('seg., sex.');
    expect(text).toContain('Sem arquivo.');
    expect(text).toContain('Sem rede.');
    expect(text).toContain('Desligado');
  });

  it('explains what an automatic story is when there is none', async () => {
    SocialStoryRulesAPI.get.mockResolvedValue({ data: { payload: [] } });
    await open();
    expect(page.wrapper.text()).toContain('Nenhum story automático ainda');
  });

  it('shows only the automatic ones of the chosen network', async () => {
    SocialStoryRulesAPI.get.mockResolvedValue({
      data: { payload: [rule(1), rule(2, { inboxes: [INBOXES[1]] })] },
    });
    await open({ inbox: 5 });
    expect(page.allByTest('story-rule')).toHaveLength(1);
    expect(page.byTest('story-rule').text()).toContain('Regra 2');
  });

  it('turns one off and says why when it cannot be turned on again', async () => {
    SocialStoryRulesAPI.update.mockResolvedValueOnce({
      data: { payload: rule(1, { active: false, next_at: null }) },
    });
    await open();
    await page.byTest('turn-rule').trigger('click');
    await flushPromises();
    expect(SocialStoryRulesAPI.update).toHaveBeenCalledWith(1, {
      active: false,
    });
    expect(page.byTest('next-story').text()).toBe('Desligado');

    SocialStoryRulesAPI.update.mockRejectedValueOnce({
      response: { data: { error: 'Escolha pelo menos uma rede.' } },
    });
    await page.byTest('turn-rule').trigger('click');
    await flushPromises();
    expect(useAlert).toHaveBeenLastCalledWith('Escolha pelo menos uma rede.');
    expect(page.byTest('turn-rule').attributes('aria-checked')).toBe('false');
  });

  it('deletes one only after asking', async () => {
    SocialStoryRulesAPI.delete.mockResolvedValue({});
    await open();
    await page.byTest('delete-rule').trigger('click');
    expect(SocialStoryRulesAPI.delete).not.toHaveBeenCalled();
    await confirm();
    expect(SocialStoryRulesAPI.delete).toHaveBeenCalledWith(1);
    expect(page.allByTest('story-rule')).toHaveLength(0);
  });

  it('shows what each time gave, with the link only while the story is up', async () => {
    const out = (id, hoursAgo) => ({
      id,
      runs_at: NOW / 1000 - hoursAgo * 3600,
      error: null,
      publication: story(id, {
        status: 'published',
        targets: [
          {
            ...INBOXES[0],
            id,
            status: 'published',
            permalink: `https://instagram/${id}`,
            published_at: NOW / 1000 - hoursAgo * 3600,
          },
        ],
      }),
    });
    SocialStoryRulesAPI.history.mockResolvedValue({
      data: {
        payload: [
          out(1, 2),
          out(2, 30),
          {
            id: 3,
            runs_at: NOW / 1000 - 40 * 3600,
            error: 'A coleção está vazia.',
            publication: null,
          },
          { id: 4, runs_at: NOW / 1000, hidden: true, publication: null },
        ],
      },
    });
    await open();
    await page.byTest('rule-history').trigger('click');
    await flushPromises();
    const [recent, old, failed, hidden] = page.allByTest('story-slot');
    expect(recent.text()).toContain('Publicado');
    expect(recent.find('a').attributes('href')).toBe('https://instagram/1');
    expect(old.find('a').exists()).toBe(false);
    expect(failed.text()).toContain('Não saiu: A coleção está vazia.');
    expect(hidden.text()).toContain(
      'Este story é de uma rede que você não atende.'
    );
  });

  it('lists the scheduled stories and opens the change of one', async () => {
    SocialPublicationsAPI.get.mockResolvedValue(
      stories([
        story(7, { mentions: ['ana', 'bia'] }),
        story(8, { story_rule: { id: 1, name: 'Bom dia' } }),
      ])
    );
    await open({ view: 'scheduled' });
    expect(SocialPublicationsAPI.get.mock.lastCall[0]).toMatchObject({
      kind: 'story',
      status: 'scheduled',
    });
    const [first, second] = page.allByTest('publication');
    expect(first.text()).toContain('Agendado');
    expect(first.text()).not.toContain('sem legenda');
    expect(second.text()).toContain('Bom dia');

    await first.trigger('click');
    expect(page.byTest('publication-details').text()).toContain(
      'Marca @ana, @bia'
    );
    await page.byTest('edit-publication').trigger('click');
    await flushPromises();
    expect(page.router.currentRoute.value).toMatchObject({
      name: 'social_stories_edit',
      params: { publicationId: '7' },
    });
  });

  it('opens on the failed ones, as the e-mail does, and says when there is none', async () => {
    await open({ view: 'failed' });
    expect(SocialPublicationsAPI.get.mock.lastCall[0].status).toBe('failed');
    expect(page.wrapper.text()).toContain('Nenhum story com falha.');
  });

  it('asks for a network when none is connected', async () => {
    SocialPublicationsAPI.get.mockResolvedValue(stories([], {}, []));
    await open();
    expect(page.wrapper.text()).toContain('Nenhuma rede social conectada');
    expect(page.byTest('new-story').exists()).toBe(false);
  });
});

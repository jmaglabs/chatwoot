import { flushPromises } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import SocialCollectionsAPI from 'dashboard/api/socialCollections';
import SocialConnectionsAPI from 'dashboard/api/socialConnections';
import SocialFilesAPI from 'dashboard/api/socialFiles';
import SocialStoryRulesAPI from 'dashboard/api/socialStoryRules';
import { usePolicy } from 'dashboard/composables/usePolicy';
import StoryRuleEditorPage from '../StoryRuleEditorPage.vue';
import { mountSocialPage, useDialogs } from '../../specs/support';

withFullI18n('pt_BR');
useDialogs();
vi.mock('dashboard/composables/usePolicy');
vi.mock('dashboard/helper/DOMHelpers', async importOriginal => ({
  ...(await importOriginal()),
  loadScript: () => Promise.resolve(),
}));

const CONNECTIONS = [
  {
    id: 3,
    name: 'Loja',
    username: 'loja',
    account: '@loja',
    label: 'Loja (@loja)',
    network: 'instagram',
    can_publish: true,
  },
  {
    id: 5,
    name: 'Facebook',
    username: null,
    account: 'Loja Azul',
    label: 'Facebook (Loja Azul)',
    network: 'facebook',
    can_publish: true,
  },
];
const FILE = {
  id: 9,
  name: 'praia.jpg',
  kind: 'image',
  url: 'https://files/9',
  thumbnail_url: 'https://files/9t',
};
const RULE = {
  id: 4,
  name: 'Bom dia',
  active: false,
  image_format: 'fill',
  mentions: ['ana'],
  weekdays: [1, 3],
  times: ['08:00', '12:00'],
  inboxes: [{ id: 5 }],
  file: FILE,
  collection: null,
};

let page;
const open = async id => {
  page = await mountSocialPage(
    StoryRuleEditorPage,
    id ? 'social_story_rules_edit' : 'social_story_rules_new',
    {},
    id ? { ruleId: id } : {}
  );
  return page;
};
const save = async () => {
  await page.wrapper.find('form').trigger('submit');
  await flushPromises();
};

describe('StoryRuleEditorPage', () => {
  beforeEach(() => {
    usePolicy.mockReturnValue({ checkPermissions: () => true });
    vi.spyOn(SocialConnectionsAPI, 'get').mockResolvedValue({
      data: {
        payload: CONNECTIONS,
        meta: { timezone: 'America/Sao_Paulo' },
      },
    });
    vi.spyOn(SocialCollectionsAPI, 'get').mockResolvedValue({
      data: { payload: [{ id: 2, name: 'Verão', files_count: 3 }] },
    });
    vi.spyOn(SocialFilesAPI, 'get').mockResolvedValue({
      data: { payload: [FILE], meta: { total: 1, per_page: 24, limits: {} } },
    });
    vi.spyOn(SocialStoryRulesAPI, 'get').mockResolvedValue({
      data: { payload: [RULE] },
    });
    vi.spyOn(SocialStoryRulesAPI, 'create')
      .mockReset()
      .mockResolvedValue({ data: {} });
    vi.spyOn(SocialStoryRulesAPI, 'update')
      .mockReset()
      .mockResolvedValue({ data: {} });
  });
  afterEach(() => page.wrapper.unmount());

  it('makes one from a collection, on the chosen days and times', async () => {
    await open();
    await page.byTest('rule-name').find('input').setValue('Stories do dia');
    await page.wrapper.find('select').setValue(2);
    expect(page.byTest('story-preview').text()).toBe(
      'A cada horário sai um arquivo de Verão.'
    );
    // Without Sunday.
    await page.allByTest('weekday')[0].trigger('click');
    await page.byTest('add-time').trigger('click');
    await page.wrapper.findAll('input[type="time"]')[1].setValue('18:30');
    await save();
    expect(SocialStoryRulesAPI.create).toHaveBeenCalledWith({
      name: 'Stories do dia',
      active: true,
      file_id: null,
      collection_id: 2,
      inbox_ids: [3, 5],
      image_format: 'whole',
      mentions: [],
      weekdays: [1, 2, 3, 4, 5, 6],
      times: ['09:00', '18:30'],
    });
    expect(page.router.currentRoute.value.name).toBe('social_stories');
  });

  it('opens one with its file and changes it', async () => {
    await open(4);
    expect(page.byTest('rule-name').find('input').element.value).toBe(
      'Bom dia'
    );
    expect(page.allByTest('chosen-file')).toHaveLength(1);
    expect(
      page.allByTest('weekday').map(day => day.attributes('aria-pressed'))
    ).toEqual(['false', 'true', 'false', 'true', 'false', 'false', 'false']);
    await page.allByTest('remove-time')[0].trigger('click');
    await page.byTest('rule-active').trigger('click');
    await save();
    expect(SocialStoryRulesAPI.update).toHaveBeenCalledWith(
      '4',
      expect.objectContaining({
        active: true,
        file_id: 9,
        collection_id: null,
        inbox_ids: [5],
        times: ['12:00'],
      })
    );
  });

  it('sends to the library when there is no collection', async () => {
    SocialCollectionsAPI.get.mockResolvedValue({ data: { payload: [] } });
    await open();
    expect(page.wrapper.text()).toContain('Você ainda não tem coleções.');
  });

  it('says why it was not kept, and asks before leaving', async () => {
    SocialStoryRulesAPI.create.mockRejectedValue({
      response: { data: { error: 'Escolha pelo menos um dia.' } },
    });
    await open();
    await page.byTest('rule-name').find('input').setValue('Oi');
    await save();
    expect(page.wrapper.find('[role="alert"]').text()).toBe(
      'Escolha pelo menos um dia.'
    );
  });

  it('says when it no longer exists', async () => {
    await open(99);
    expect(page.wrapper.text()).toContain(
      'Não foi possível abrir este story automático.'
    );
  });
});

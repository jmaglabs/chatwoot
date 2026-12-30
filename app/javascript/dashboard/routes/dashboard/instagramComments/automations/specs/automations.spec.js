import { flushPromises, mount } from '@vue/test-utils';
import { createRouter, createMemoryHistory, RouterView } from 'vue-router';
import { createStore } from 'vuex';
import { withFullI18n } from 'test-i18n';
import InstagramCommentAutomationsAPI from 'dashboard/api/instagramCommentAutomations';
import InstagramPostsAPI from 'dashboard/api/instagramPosts';
import { AUTOMATION_ROUTES, routes } from '../../instagramComments.routes';

withFullI18n('pt_BR');
HTMLDialogElement.prototype.showModal = function showModal() {
  this.setAttribute('open', '');
};
HTMLDialogElement.prototype.close = function close() {
  this.removeAttribute('open');
};
const alert = vi.hoisted(() => vi.fn());
// The tabs have their own spec.
vi.mock('dashboard/components-next/screenTabs/ScreenTabs.vue', () => ({
  default: { props: ['group'], template: '<nav />' },
}));
vi.mock('dashboard/composables', async importOriginal => ({
  ...(await importOriginal()),
  useAlert: alert,
}));

const automation = (attributes = {}) => ({
  id: 5,
  name: 'Link da promoção',
  inbox_id: 3,
  inbox_name: 'Loja',
  enabled: false,
  all_posts: false,
  post_ids: [9],
  posts: [{ id: 9, caption: 'Publicação antiga', posted_at: 1700000000 }],
  match_type: 'contains',
  keywords: ['quero', 'link'],
  once_per_post: false,
  direct_text: 'Oi, {usuario}!',
  direct_buttons: [{ title: 'Ver', url: 'https://loja.test' }],
  public_replies: ['Te chamei no direct!'],
  ai_mode: 'off',
  ai_instructions: null,
  ai_daily_limit: 50,
  ai_human_topics: ['complaint', 'price', 'offense'],
  done_count: 12,
  to_approve_count: 0,
  failed_count: 1,
  ...attributes,
});
const answer = (payload, meta = {}) => ({ data: { payload, meta } });
const refusal = message => ({ response: { status: 422, data: { message } } });

let wrapper;
let router;
const open = async (name, params = {}) => {
  router = createRouter({
    history: createMemoryHistory(),
    routes: [
      ...routes.map(route => ({
        ...route,
        path: `/app/accounts/:accountId/${route.path}`,
      })),
      {
        path: '/app/accounts/:accountId/conversations/:conversation_id',
        name: 'inbox_conversation',
        component: { template: '<div />' },
      },
    ],
  });
  await router.push({ name, params: { accountId: 1, ...params } });
  wrapper = mount(RouterView, {
    global: {
      plugins: [
        router,
        createStore({
          getters: {
            getCurrentAccountId: () => 1,
            'globalConfig/isACustomBrandedInstance': () => false,
          },
        }),
      ],
      stubs: { TeleportWithDirection: { template: '<div><slot /></div>' } },
    },
    attachTo: document.body,
  });
  await flushPromises();
};
const byTest = name => wrapper.find(`[data-testid="${name}"]`);
const allByTest = name => wrapper.findAll(`[data-testid="${name}"]`);
const labelled = text =>
  wrapper.findAll('label').find(label => label.text().startsWith(text));
const field = text =>
  wrapper.find(`[id="${labelled(text).attributes('for')}"]`);
const submit = async () => {
  await wrapper.find('form').trigger('submit');
  await flushPromises();
};

describe('automations of Instagram comments', () => {
  // The pages are loaded on demand: the first test must not wait for it.
  beforeAll(
    () =>
      Promise.all(
        routes
          .map(({ component }) => component)
          .filter(component => typeof component === 'function')
          .map(component => component())
      ),
    60000
  );
  beforeEach(() => {
    alert.mockReset();
    ['get', 'show', 'create', 'update', 'delete', 'runs'].forEach(name =>
      vi.spyOn(InstagramCommentAutomationsAPI, name).mockReset()
    );
    ['get', 'sync'].forEach(name =>
      vi.spyOn(InstagramPostsAPI, name).mockReset()
    );
    InstagramPostsAPI.get.mockResolvedValue(
      answer([{ id: 1, caption: 'Publicação 1', posted_at: 1766000000 }], {
        inbox_id: 3,
        awaiting_count: 0,
        inboxes: [{ id: 3, name: 'Loja' }],
      })
    );
    InstagramPostsAPI.sync.mockResolvedValue(answer([], { after: null }));
    InstagramCommentAutomationsAPI.get.mockResolvedValue(
      answer([automation()], { paused: false, ai_ready: true })
    );
    InstagramCommentAutomationsAPI.show.mockResolvedValue(
      answer(automation(), { ai_ready: false })
    );
  });
  afterEach(() => wrapper.unmount());

  describe('list', () => {
    it('tells what each one does and how it went', async () => {
      await open(AUTOMATION_ROUTES.LIST);

      const text = byTest('automation').text();
      [
        'Link da promoção',
        'Palavras: quero, link',
        '1 publicação escolhida',
        '12 comentários respondidos',
        '1 falha',
        'Desligada',
      ].forEach(part => expect(text).toContain(part));
      expect(wrapper.text()).not.toContain('pausados');
    });

    it('tells how the AI answers and what waits for approval', async () => {
      InstagramCommentAutomationsAPI.get.mockResolvedValue(
        answer([automation({ ai_mode: 'suggest', to_approve_count: 2 })], {})
      );
      await open(AUTOMATION_ROUTES.LIST);

      const text = byTest('automation').text();
      expect(text).toContain('IA sugere, equipe aprova');
      expect(text).toContain('2 respostas para aprovar');
    });

    it('turns on, and stays off when it is refused', async () => {
      await open(AUTOMATION_ROUTES.LIST);
      const toggle = wrapper.find('[role="switch"]');
      expect(toggle.attributes('aria-label')).toContain('Link da promoção');

      InstagramCommentAutomationsAPI.update.mockRejectedValueOnce(
        refusal('Escolha as publicações.')
      );
      await toggle.trigger('click');
      await flushPromises();
      expect(alert).toHaveBeenCalledWith('Escolha as publicações.');
      expect(toggle.attributes('aria-checked')).toBe('false');

      InstagramCommentAutomationsAPI.update.mockResolvedValueOnce({});
      await toggle.trigger('click');
      await flushPromises();
      expect(InstagramCommentAutomationsAPI.update).toHaveBeenLastCalledWith(
        5,
        { enabled: true }
      );
      expect(toggle.attributes('aria-checked')).toBe('true');
    });

    it('deletes only after the confirmation', async () => {
      InstagramCommentAutomationsAPI.delete.mockResolvedValue({});
      await open(AUTOMATION_ROUTES.LIST);

      await byTest('delete-automation').trigger('click');
      expect(InstagramCommentAutomationsAPI.delete).not.toHaveBeenCalled();

      const dialog = wrapper.find('dialog[open]');
      expect(dialog.text()).toContain('Link da promoção');
      const confirm = dialog.findAll('button').at(-1);
      expect(confirm.text()).toBe('Apagar');
      await confirm.trigger('click');
      await flushPromises();
      expect(InstagramCommentAutomationsAPI.delete).toHaveBeenCalledWith(5);
      expect(byTest('automation').exists()).toBe(false);
    });

    it('warns when the account is paused, and offers to try again on an error', async () => {
      InstagramCommentAutomationsAPI.get.mockRejectedValueOnce(new Error());
      await open(AUTOMATION_ROUTES.LIST);
      expect(wrapper.find('[role="alert"]').text()).toContain('Tente de novo');

      InstagramCommentAutomationsAPI.get.mockResolvedValueOnce(
        answer([automation()], { paused: true })
      );
      await wrapper
        .findAll('button')
        .find(button => button.text() === 'Tentar de novo')
        .trigger('click');
      await flushPromises();
      expect(wrapper.text()).toContain('envios automáticos da conta');
    });
  });

  describe('editor', () => {
    it('asks for the choices it does not make, and then creates it', async () => {
      InstagramCommentAutomationsAPI.create.mockResolvedValue({});
      await open(AUTOMATION_ROUTES.NEW);
      const error = () => wrapper.find('form [role="alert"]').text();

      await submit();
      expect(error()).toBe('Dê um nome para a automação.');
      await field('Nome da automação').setValue('Link');
      await submit();
      expect(error()).toBe('Escolha em quais publicações ela vale.');
      await labelled('Só nas que eu escolher').find('input').setValue();
      await submit();
      expect(error()).toBe('Escolha quais comentários ela responde.');
      expect(InstagramCommentAutomationsAPI.create).not.toHaveBeenCalled();

      await byTest('pick-post').find('input').setValue(true);
      await labelled('Comentários que tenham').find('input').setValue();
      await field('Palavras ou frases').setValue('quero, link');
      await field('Mensagem privada').setValue('Aqui está');
      await byTest('add-link-button').trigger('click');
      const [title, url] = byTest('link-button').findAll('input');
      await title.setValue('Ver');
      await url.setValue('https://loja.test');
      await byTest('add-public-reply').trigger('click');
      await field('Versão 1').setValue('Te chamei!');
      await submit();

      expect(InstagramCommentAutomationsAPI.create).toHaveBeenCalledWith({
        inbox_id: 3,
        name: 'Link',
        all_posts: false,
        post_ids: [1],
        match_type: 'contains',
        keywords: ['quero', ' link'],
        once_per_post: false,
        direct_text: 'Aqui está',
        direct_buttons: [{ title: 'Ver', url: 'https://loja.test' }],
        public_replies: ['Te chamei!'],
        ai_mode: 'off',
        ai_instructions: '',
        ai_daily_limit: 50,
        ai_human_topics: ['complaint', 'price', 'offense'],
      });
      expect(router.currentRoute.value.name).toBe(AUTOMATION_ROUTES.LIST);
      expect(alert.mock.calls[0][0]).toContain('ainda desligada');
    });

    it('asks for the inbox when there is more than one', async () => {
      InstagramPostsAPI.get.mockResolvedValue(
        answer([], {
          inbox_id: 3,
          inboxes: [
            { id: 3, name: 'Loja', label: 'Loja (@loja)' },
            { id: 4, name: 'Facebook', label: 'Facebook (Loja Azul)' },
          ],
        })
      );
      await open(AUTOMATION_ROUTES.NEW);

      await submit();
      expect(wrapper.find('form [role="alert"]').text()).toBe(
        'Escolha a caixa.'
      );
      expect(wrapper.find('select').text()).toContain('Facebook (Loja Azul)');
      await wrapper.find('select').setValue(4);
      await flushPromises();
      expect(InstagramPostsAPI.get.mock.lastCall[0].inbox_id).toBe(4);
    });

    it('changes the ready texts for the AI, and warns when there is none', async () => {
      InstagramCommentAutomationsAPI.update.mockResolvedValue({});
      await open(AUTOMATION_ROUTES.EDIT, { automationId: 5 });
      expect(byTest('public-reply').exists()).toBe(true);

      await labelled('A IA sugere').find('input').setValue();
      expect(byTest('public-reply').exists()).toBe(false);
      expect(wrapper.text()).toContain('A IA desta conta está desligada');
      await field('O que a IA precisa saber').setValue('Entregamos no Brasil.');
      await field('Limite de respostas').setValue('20');
      await labelled('Preço').find('input').setValue(false);
      await submit();

      expect(InstagramCommentAutomationsAPI.update).toHaveBeenCalledWith(
        5,
        expect.objectContaining({
          ai_mode: 'suggest',
          ai_instructions: 'Entregamos no Brasil.',
          ai_human_topics: ['complaint', 'offense'],
          public_replies: ['Te chamei no direct!'],
        })
      );
      const [, saved] = InstagramCommentAutomationsAPI.update.mock.lastCall;
      expect(Number(saved.ai_daily_limit)).toBe(20);
    });

    it('opens what was saved, with the older chosen posts, and shows why it was refused', async () => {
      InstagramCommentAutomationsAPI.update.mockRejectedValue(
        refusal('O link do botão não abre.')
      );
      await open(AUTOMATION_ROUTES.EDIT, { automationId: 5 });

      expect(field('Palavras ou frases').element.value).toBe('quero, link');
      expect(field('Mensagem privada').element.value).toBe('Oi, {usuario}!');
      expect(
        allByTest('pick-post').map(post => [
          post.text().split('caption')[0].includes('antiga'),
          post.find('input').element.checked,
        ])
      ).toEqual([
        [true, true],
        [false, false],
      ]);

      await submit();
      expect(wrapper.find('form [role="alert"]').text()).toBe(
        'O link do botão não abre.'
      );
      expect(router.currentRoute.value.name).toBe(AUTOMATION_ROUTES.EDIT);
    });
  });

  it('shows the history page by page, with what failed and why', async () => {
    const run = (id, attributes) => ({
      id,
      status: 'done',
      error: null,
      username: `pessoa_${id}`,
      text: 'Quero!',
      created_at: 1766000000,
      direct_sent: true,
      public_replied: true,
      conversation_id: 70 + id,
      post: { id: 1, caption: 'Publicação 1' },
      ...attributes,
    });
    const failed = run(1, {
      status: 'failed',
      error: 'O comentário foi apagado.',
      direct_sent: false,
      public_replied: false,
      conversation_id: null,
    });
    InstagramCommentAutomationsAPI.runs
      .mockResolvedValueOnce(
        answer(
          [
            run(3, { status: 'for_team', error: 'A IA deixou para a equipe.' }),
            run(2, { ai_reply: 'Temos sim!' }),
          ],
          { next_page: 2 }
        )
      )
      .mockResolvedValueOnce(answer([run(2), failed], { next_page: null }));
    await open(AUTOMATION_ROUTES.HISTORY, { automationId: 5 });

    expect(wrapper.text()).toContain('Link da promoção');
    expect(allByTest('automation-run')).toHaveLength(2);
    expect(byTest('automation-run').find('a').attributes('href')).toBe(
      '/app/accounts/1/conversations/73'
    );

    await byTest('more-runs').trigger('click');
    await flushPromises();
    const rows = allByTest('automation-run').map(row => row.text());
    expect(rows).toHaveLength(3);
    expect(rows[2]).toContain('Falhou');
    expect(rows[2]).toContain('O comentário foi apagado.');
    expect(rows[0]).toContain('Ficou para a equipe');
    expect(rows[1]).toContain('IA: Temos sim!');
    expect(rows[2]).not.toContain('Mensagem privada enviada');
    expect(byTest('more-runs').exists()).toBe(false);
  });
});

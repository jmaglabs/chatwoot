import { flushPromises, mount } from '@vue/test-utils';
import { createRouter, createMemoryHistory } from 'vue-router';
import { createStore } from 'vuex';
import { withFullI18n } from 'test-i18n';
import InstagramCommentsAPI from 'dashboard/api/instagramComments';
import InstagramPostsAPI from 'dashboard/api/instagramPosts';
import InstagramCommentReplyAllAPI from 'dashboard/api/instagramCommentReplyAll';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { emitter } from 'shared/helpers/mitt';
import ScreenTabs from 'dashboard/components-next/screenTabs/ScreenTabs.vue';
import InstagramCommentsPage from '../InstagramCommentsPage.vue';

withFullI18n('pt_BR');
HTMLDialogElement.prototype.showModal = function showModal() {
  this.setAttribute('open', '');
};
HTMLDialogElement.prototype.close = function close() {
  this.removeAttribute('open');
};
// The tabs have their own spec.
vi.mock('dashboard/components-next/screenTabs/ScreenTabs.vue', () => ({
  default: { props: ['group'], template: '<nav />' },
}));
vi.mock('dashboard/composables/usePolicy');

vi.mock('dashboard/helper/DOMHelpers', async importOriginal => ({
  ...(await importOriginal()),
  loadScript: () => Promise.resolve(),
}));

const alert = vi.hoisted(() => vi.fn());
vi.mock('dashboard/composables', async importOriginal => ({
  ...(await importOriginal()),
  useAlert: alert,
}));

// Fictitious people only.
const post = (id, attributes = {}) => ({
  id,
  inbox_id: 3,
  caption: `Publicação ${id}`,
  permalink: `https://www.instagram.com/p/${id}/`,
  thumbnail_url: null,
  posted_at: 1766000000 + id,
  comments_count: 2,
  awaiting_count: 0,
  ...attributes,
});
const comment = (id, attributes = {}) => ({
  id,
  username: `pessoa_${id}`,
  profile_url: `https://www.instagram.com/pessoa_${id}/`,
  text: `Comentário ${id}`,
  from_me: false,
  live: false,
  hidden: false,
  like_count: 0,
  commented_at: 1766000000,
  awaiting_reply: true,
  can: { reply: true, private_reply: true, hide: true, delete: true },
  user_name: null,
  private_replied_at: null,
  conversation_id: null,
  ...attributes,
});
const thread = (id, attributes = {}) => ({
  ...comment(id),
  post: post(1),
  replies: [],
  ...attributes,
});

const answerPosts = (payload, inboxes = [{ id: 3, name: 'Loja' }]) =>
  InstagramPostsAPI.get.mockResolvedValue({
    data: {
      payload,
      meta: { inbox_id: inboxes[0]?.id ?? null, awaiting_count: 1, inboxes },
    },
  });
const answerComments = (payload, nextPage = null) =>
  InstagramCommentsAPI.get.mockResolvedValue({
    data: { payload, meta: { next_page: nextPage } },
  });

let wrapper;
const reauthorize = vi.fn();
const mountPage = async (
  query = {},
  {
    allowed = true,
    admin = true,
    ai = true,
    channelType = 'Channel::Instagram',
  } = {}
) => {
  usePolicy.mockReturnValue({
    can: () => allowed,
    checkPermissions: () => admin,
    isFeatureFlagEnabled: () => ai,
  });
  const path = '/app/accounts/:accountId/instagram/comments';
  const page = { template: '<div />' };
  const router = createRouter({
    history: createMemoryHistory(),
    routes: [
      { path, name: 'instagram_comments', component: page },
      {
        path: '/app/accounts/:accountId/conversations/:conversation_id',
        name: 'inbox_conversation',
        component: page,
      },
      {
        path: '/app/accounts/:accountId/instagram/automations',
        name: 'instagram_comment_automations',
        component: page,
      },
    ],
  });
  await router.push({
    name: 'instagram_comments',
    params: { accountId: 1 },
    query,
  });
  const store = createStore({
    getters: {
      getCurrentAccountId: () => 1,
      getUISettings: () => ({}),
      'inboxes/getInbox': () => id => ({ id, channel_type: channelType }),
    },
    actions: { 'inboxes/reauthorizeFacebookPage': reauthorize },
  });
  wrapper = mount(InstagramCommentsPage, {
    global: {
      plugins: [router, store],
      stubs: { TeleportWithDirection: { template: '<div><slot /></div>' } },
    },
    attachTo: document.body,
  });
  await flushPromises();
  return { wrapper, router };
};
const byTest = name => wrapper.find(`[data-testid="${name}"]`);
const allByTest = name => wrapper.findAll(`[data-testid="${name}"]`);
const openDialog = () => wrapper.find('dialog[open]');

describe('InstagramCommentsPage', () => {
  beforeEach(() => {
    alert.mockReset();
    [
      'get',
      'reply',
      'privateReply',
      'approveSuggestion',
      'discardSuggestion',
      'hide',
      'unhide',
      'delete',
    ].forEach(name => vi.spyOn(InstagramCommentsAPI, name).mockReset());
    ['get', 'sync', 'syncComments'].forEach(name =>
      vi.spyOn(InstagramPostsAPI, name).mockReset()
    );
    vi.spyOn(InstagramCommentReplyAllAPI, 'get')
      .mockReset()
      .mockResolvedValue({ data: { estimate: null, run: null } });
    answerPosts([post(1), post(2, { awaiting_count: 3 })]);
    answerComments([thread(10)]);
    InstagramPostsAPI.sync.mockResolvedValue({
      data: { payload: [post(3)], meta: { after: null } },
    });
    InstagramPostsAPI.syncComments.mockResolvedValue({
      data: { meta: { after: null } },
    });
  });
  afterEach(() => {
    wrapper.unmount();
    vi.useRealTimers();
  });

  it('tells which account each network is', async () => {
    answerPosts(
      [post(1)],
      [
        { id: 3, name: 'Loja', label: 'Loja (@loja)' },
        { id: 5, name: 'Facebook', label: 'Facebook (Loja Azul)' },
      ]
    );
    await mountPage();
    expect(
      byTest('instagram-inbox')
        .findAll('option')
        .map(item => item.text())
    ).toEqual(['Loja (@loja)', 'Facebook (Loja Azul)']);
  });

  it('shows the ad of a comment made on an ad', async () => {
    answerComments([
      thread(10, { ad: { title: 'Promoção' } }),
      thread(11, { ad: { title: null } }),
      thread(12, { ad: null }),
    ]);
    await mountPage({ post: 1 });
    expect(allByTest('comment-ad').map(ad => ad.text())).toEqual([
      'No anúncio: Promoção',
      'Em um anúncio',
    ]);
  });

  it('has the automations as a tab next to the comments', async () => {
    await mountPage();
    expect(wrapper.getComponent(ScreenTabs).props('group')).toBe('comments');
  });

  it('offers “reply to all” to administrators of an account with AI', async () => {
    await mountPage();
    expect(byTest('instagram-reply-all').text()).toBe('Responder todos com IA');
    expect(InstagramCommentReplyAllAPI.get).toHaveBeenCalledWith({
      inboxId: 3,
    });
    await byTest('instagram-reply-all').trigger('click');
    await flushPromises();
    expect(openDialog().text()).toContain('Responder todos com IA');
    wrapper.unmount();

    InstagramCommentReplyAllAPI.get.mockClear();
    await mountPage({}, { admin: false });
    expect(byTest('instagram-reply-all').exists()).toBe(false);
    wrapper.unmount();

    await mountPage({}, { ai: false });
    expect(byTest('instagram-reply-all').exists()).toBe(false);
    expect(InstagramCommentReplyAllAPI.get).not.toHaveBeenCalled();
  });

  it('marks and filters what the AI left for a person', async () => {
    answerComments([thread(10, { needs_you: true })]);
    const { router } = await mountPage({ post: 'all', filter: 'needs_you' });
    expect(InstagramCommentsAPI.get).toHaveBeenLastCalledWith(
      expect.objectContaining({ filter: 'needs_you' })
    );
    expect(byTest('comment-needs-you').text()).toBe('Precisa de você');

    await router.push({ query: { post: 'all' } });
    await flushPromises();
    await wrapper
      .findAll('[data-testid="instagram-filters"] button')[0]
      .trigger('click');
    await flushPromises();
    await router.push({ query: { post: 'all', filter: 'needs_you' } });
    await flushPromises();
    expect(InstagramCommentsAPI.get).toHaveBeenLastCalledWith(
      expect.objectContaining({ filter: 'needs_you' })
    );
  });

  it.each(['awaiting', 'suggested'])(
    'opens on the list the address asks for (%s)',
    async asked => {
      await mountPage({ post: 'all', filter: asked });
      expect(InstagramCommentsAPI.get).toHaveBeenLastCalledWith(
        expect.objectContaining({ filter: asked })
      );
    }
  );

  it('opens on every comment when the address asks for a list it does not know', async () => {
    await mountPage({ post: 'all', filter: 'hidden' });
    expect(InstagramCommentsAPI.get).toHaveBeenLastCalledWith(
      expect.objectContaining({ filter: undefined })
    );
  });

  it('shows the kept posts with the ones read from Instagram, newest first', async () => {
    await mountPage();
    const posts = allByTest('instagram-post').map(item => item.text());
    expect(posts).toHaveLength(3);
    expect(posts[0]).toContain('Publicação 3');
    expect(posts[1]).toContain('3 sem resposta');
    // Every post: only what Chatwoot keeps.
    expect(InstagramPostsAPI.syncComments).not.toHaveBeenCalled();
    expect(byTest('comment-thread').text()).toContain('Comentário 10');
  });

  it('opens the comments of a post and reads them from Instagram', async () => {
    const { router } = await mountPage();
    await allByTest('instagram-post')[1].trigger('click');
    await flushPromises();
    expect(router.currentRoute.value.query.post).toBe('2');
    expect(InstagramCommentsAPI.get).toHaveBeenLastCalledWith(
      expect.objectContaining({ inbox_id: 3, post_id: 2, page: 1 })
    );
    expect(InstagramPostsAPI.syncComments).toHaveBeenCalledWith(
      2,
      expect.anything()
    );
    await byTest('instagram-back').trigger('click');
    await flushPromises();
    expect(router.currentRoute.value.query.post).toBeUndefined();
  });

  it('keeps what is saved on the screen when Instagram does not answer', async () => {
    InstagramPostsAPI.syncComments.mockRejectedValue({
      response: { data: { error: 'O Instagram desconectou esta caixa.' } },
    });
    await mountPage({ post: '1' });
    expect(wrapper.text()).toContain('O Instagram desconectou esta caixa.');
    expect(byTest('comment-thread').exists()).toBe(true);
  });

  describe('with a Facebook page', () => {
    const channelType = 'Channel::FacebookPage';
    const noPermission = {
      response: {
        data: { error: 'A Meta não liberou.', code: 'permission' },
      },
    };

    it('shows who commented by name, without a link or an @', async () => {
      const person = { username: 'Maria Silva', profile_url: null };
      answerComments([
        thread(10, { ...person, replies: [comment(12, person)] }),
      ]);
      await mountPage({ post: '1' }, { channelType });
      const header = byTest('comment').find('header');
      expect(header.text()).toContain('Maria Silva');
      expect(header.text()).not.toContain('@');
      expect(header.find('a').exists()).toBe(false);
      await allByTest('comment-reply')[1].trigger('click');
      expect(wrapper.find('textarea').element.value).toBe('');
    });

    it('says that Facebook sent no name and links to the comment there', async () => {
      const url = 'https://www.facebook.com/1/posts/2?comment_id=3';
      answerComments([
        thread(10, {
          username: null,
          profile_url: null,
          unnamed_by_facebook: true,
          url,
        }),
      ]);
      await mountPage({ post: '1' }, { channelType });
      expect(byTest('comment').text()).toContain(
        'Nome não informado pelo Facebook'
      );
      const link = byTest('comment-open-facebook');
      expect(link.text()).toBe('Ver no Facebook');
      expect(link.attributes('href')).toBe(url);
      expect(link.attributes('target')).toBe('_blank');
    });

    it('connects the page again, asking for the comments, and reads them', async () => {
      InstagramPostsAPI.sync.mockRejectedValueOnce(noPermission);
      await mountPage({}, { channelType });
      expect(wrapper.text()).toContain('A Meta não liberou.');
      expect(wrapper.text()).toContain('Suas conversas continuam funcionando');

      window.chatwootConfig = {};
      window.FB = {
        init: vi.fn(),
        AppEvents: { logPageView: vi.fn() },
        login: vi.fn(answer =>
          answer({ status: 'connected', authResponse: { accessToken: 'abc' } })
        ),
      };
      await byTest('reconnect-page').trigger('click');
      await flushPromises();
      expect(window.FB.login.mock.calls[0][1].scope).toContain(
        'pages_read_user_content,pages_manage_engagement'
      );
      expect(reauthorize.mock.calls[0][1]).toEqual({
        omniauthToken: 'abc',
        inboxId: 3,
        comments: true,
      });
      expect(InstagramPostsAPI.sync).toHaveBeenCalledTimes(2);
      expect(byTest('reconnect-page').exists()).toBe(false);
    });

    it('offers it when an answer is refused, and only to administrators', async () => {
      InstagramCommentsAPI.unhide.mockRejectedValue(noPermission);
      answerComments([thread(10, { hidden: true })]);
      await mountPage({ post: '1' }, { channelType });
      expect(byTest('reconnect-page').exists()).toBe(false);
      await byTest('comment-unhide').trigger('click');
      await flushPromises();
      expect(byTest('reconnect-page').exists()).toBe(true);
      wrapper.unmount();

      InstagramPostsAPI.sync.mockRejectedValue(noPermission);
      await mountPage({}, { channelType, admin: false });
      expect(wrapper.text()).toContain('A Meta não liberou.');
      expect(byTest('reconnect-page').exists()).toBe(false);
    });

    it('does not offer it to an Instagram inbox', async () => {
      InstagramPostsAPI.sync.mockRejectedValue(noPermission);
      await mountPage();
      expect(wrapper.text()).toContain('A Meta não liberou.');
      expect(byTest('reconnect-page').exists()).toBe(false);
    });
  });

  it('says when there is no inbox that reads comments', async () => {
    answerPosts([], []);
    await mountPage();
    expect(wrapper.text()).toContain('Nenhuma caixa com comentários');
    expect(InstagramPostsAPI.sync).not.toHaveBeenCalled();
    expect(InstagramCommentsAPI.get).not.toHaveBeenCalled();
  });

  it('answers in public and shows the answer in the thread', async () => {
    InstagramCommentsAPI.reply.mockResolvedValue({
      data: thread(10, {
        awaiting_reply: false,
        replies: [comment(11, { from_me: true, text: 'Oi! Tudo bem?' })],
      }),
    });
    await mountPage({ post: '1' });
    await byTest('comment-reply').trigger('click');
    expect(byTest('instagram-send').attributes('disabled')).toBeDefined();
    await wrapper.find('textarea').setValue('Oi! Tudo bem?');
    await wrapper.find('article form').trigger('submit');
    await flushPromises();
    expect(InstagramCommentsAPI.reply).toHaveBeenCalledWith(
      10,
      'Oi! Tudo bem?'
    );
    expect(wrapper.find('textarea').exists()).toBe(false);
    expect(byTest('comment-thread').text()).toContain('Seu perfil');
  });

  it('keeps the text and shows the reason when an answer is refused', async () => {
    InstagramCommentsAPI.privateReply.mockRejectedValue({
      response: {
        data: { error: 'Já existe uma conversa.', conversation_id: 77 },
      },
    });
    await mountPage({ post: '1' });
    await byTest('comment-private-reply').trigger('click');
    await wrapper.find('textarea').setValue('Oi!');
    await wrapper.find('article form').trigger('submit');
    await flushPromises();
    const error = wrapper.find('[role="alert"]');
    expect(error.text()).toContain('Já existe uma conversa.');
    expect(error.find('a').attributes('href')).toContain('/conversations/77');
    expect(wrapper.find('textarea').element.value).toBe('Oi!');
  });

  it('mentions the person when answering a reply', async () => {
    answerComments([thread(10, { replies: [comment(12)] })]);
    await mountPage({ post: '1' });
    await allByTest('comment-reply')[1].trigger('click');
    expect(wrapper.find('textarea').element.value).toBe('@pessoa_12 ');
  });

  describe('with a reply suggested by the AI', () => {
    const ai = {
      suggestion: 'Temos sim!',
      sending: false,
      direct: 'Oi! Aqui.',
    };
    const suggestion = () => byTest('ai-suggestion');

    it('publishes it as the person left it', async () => {
      answerComments([thread(10, { ai })]);
      await mountPage({ post: '1' });
      expect(suggestion().text()).toContain('Oi! Aqui.');
      expect(suggestion().find('textarea').element.value).toBe('Temos sim!');

      InstagramCommentsAPI.approveSuggestion.mockRejectedValueOnce({
        response: { data: { error: 'O Instagram não aceitou o envio.' } },
      });
      await suggestion().find('textarea').setValue('Temos sim, vem!');
      await suggestion().trigger('submit');
      await flushPromises();
      expect(suggestion().find('[role="alert"]').text()).toBe(
        'O Instagram não aceitou o envio.'
      );
      expect(suggestion().find('textarea').element.value).toBe(
        'Temos sim, vem!'
      );

      InstagramCommentsAPI.approveSuggestion.mockResolvedValue({
        data: thread(10, { awaiting_reply: false, ai: null }),
      });
      await suggestion().trigger('submit');
      await flushPromises();
      expect(InstagramCommentsAPI.approveSuggestion).toHaveBeenLastCalledWith(
        10,
        'Temos sim, vem!'
      );
      expect(suggestion().exists()).toBe(false);
    });

    it('discards it and says that the comment stays with the team', async () => {
      answerComments([thread(10, { ai })]);
      InstagramCommentsAPI.discardSuggestion.mockResolvedValue({
        data: thread(10, { ai: { note: 'A sugestão da IA foi descartada.' } }),
      });
      await mountPage({ post: '1' });
      await byTest('discard-suggestion').trigger('click');
      await flushPromises();
      expect(InstagramCommentsAPI.discardSuggestion).toHaveBeenCalledWith(10);
      expect(suggestion().exists()).toBe(false);
      expect(wrapper.text()).toContain('A sugestão da IA foi descartada.');
    });

    it('only shows it when it is on its way or to who cannot answer', async () => {
      answerComments([thread(10, { ai: { ...ai, sending: true } })]);
      await mountPage({ post: '1' });
      expect(suggestion().text()).toContain('Aprovada.');
      expect(byTest('publish-suggestion').exists()).toBe(false);
      wrapper.unmount();

      answerComments([thread(10, { ai })]);
      await mountPage({ post: '1' }, { allowed: false, admin: false });
      expect(suggestion().text()).toContain('Temos sim!');
      expect(byTest('publish-suggestion').exists()).toBe(false);
    });
  });

  it.each([
    ['comment-hide', 'hide', { data: thread(10, { hidden: true }) }],
    ['comment-delete', 'delete', { data: '' }],
  ])('asks before %s', async (button, method, response) => {
    InstagramCommentsAPI[method].mockResolvedValue(response);
    await mountPage({ post: '1' });
    await byTest(button).trigger('click');
    expect(InstagramCommentsAPI[method]).not.toHaveBeenCalled();
    await openDialog().find('form').trigger('submit');
    await flushPromises();
    expect(InstagramCommentsAPI[method]).toHaveBeenCalledWith(10);
    expect(openDialog().exists()).toBe(false);
  });

  it('offers only what the person and Instagram allow', async () => {
    await mountPage({ post: '1' }, { admin: false });
    expect(byTest('comment-hide').exists()).toBe(true);
    expect(byTest('comment-delete').exists()).toBe(false);
    wrapper.unmount();

    await mountPage({ post: '1' }, { allowed: false, admin: false });
    ['reply', 'private-reply', 'hide', 'delete'].forEach(name =>
      expect(byTest(`comment-${name}`).exists()).toBe(false)
    );
    wrapper.unmount();

    answerComments([
      thread(10, {
        can: { reply: false, private_reply: false, hide: false, delete: false },
      }),
    ]);
    await mountPage({ post: '1' });
    expect(allByTest('comment-reply')).toHaveLength(0);
  });

  it('filters, and loads the next page together with the open ones', async () => {
    await mountPage({ post: 'all' });
    await wrapper
      .findAll('[data-testid="instagram-filters"] button')[1]
      .trigger('click');
    await flushPromises();
    expect(InstagramCommentsAPI.get).toHaveBeenLastCalledWith(
      expect.objectContaining({ filter: 'awaiting', post_id: undefined })
    );

    InstagramCommentsAPI.get.mockImplementation(async ({ page }) => ({
      data: {
        payload: [thread(page)],
        meta: { next_page: page < 3 ? page + 1 : null },
      },
    }));
    await wrapper
      .findAll('[data-testid="instagram-filters"] button')[0]
      .trigger('click');
    await flushPromises();
    expect(allByTest('comment-thread')).toHaveLength(1);
    await byTest('instagram-more-comments').trigger('click');
    await flushPromises();
    expect(allByTest('comment-thread')).toHaveLength(2);
  });

  it('brings older comments from Instagram when the kept ones end', async () => {
    InstagramPostsAPI.syncComments.mockResolvedValueOnce({
      data: { meta: { after: 'cursor-2' } },
    });
    await mountPage({ post: '1' });
    await byTest('instagram-more-comments').trigger('click');
    await flushPromises();
    expect(InstagramPostsAPI.syncComments).toHaveBeenLastCalledWith(
      1,
      expect.objectContaining({ after: 'cursor-2' })
    );
    expect(byTest('instagram-more-comments').exists()).toBe(false);
  });

  it('reads again when a comment of the open post comes, and only then', async () => {
    await mountPage({ post: '1' });
    vi.useFakeTimers();
    InstagramCommentsAPI.get.mockClear();
    const tell = data =>
      emitter.emit(BUS_EVENTS.INSTAGRAM_COMMENTS_UPDATED, data);
    tell({ inbox_id: 3, post_id: 2 });
    tell({ inbox_id: 9, post_id: 1 });
    await vi.advanceTimersByTimeAsync(2000);
    expect(InstagramCommentsAPI.get).not.toHaveBeenCalled();
    answerComments([thread(20), thread(10)]);
    tell({ inbox_id: 3, post_id: 1 });
    tell({ inbox_id: 3, post_id: 1 });
    await vi.advanceTimersByTimeAsync(2000);
    expect(InstagramCommentsAPI.get).toHaveBeenCalledTimes(1);
    expect(allByTest('comment-thread')).toHaveLength(2);
  });
});

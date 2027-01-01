import {
  enableAutoUnmount,
  flushPromises,
  mount,
  RouterLinkStub,
} from '@vue/test-utils';
import { computed, ref } from 'vue';
import { withFullI18n } from 'test-i18n';
import CrmAiActionApprovalsAPI from 'dashboard/api/crmAiActionApprovals';
import GoogleBusinessReviewsAPI from 'dashboard/api/googleBusinessReviews';
import InstagramCommentsAPI from 'dashboard/api/instagramComments';
import NeedsYouDecide from '../components/NeedsYouDecide.vue';

withFullI18n('pt_BR');
enableAutoUnmount(afterEach);

// What the role of the person allows, and what the account uses.
const state = vi.hoisted(() => ({
  can: [],
  team: true,
  inboxes: [],
  google: true,
}));

// The groups that reuse a whole screen only report how many wait there.
const { reused } = vi.hoisted(() => ({
  reused: count => ({
    default: {
      emits: ['count', 'failed'],
      mounted() {
        this.$emit('count', count);
      },
      template: '<div />',
    },
  }),
}));

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: ref(1),
    accountScopedRoute: (name, params, query = {}) => ({ name, params, query }),
  }),
}));
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({
    can: permission => state.can.includes(permission),
    shouldShow: (flag, permissions) => !permissions.length || state.team,
  }),
}));
vi.mock('dashboard/composables/useSocialAccess', async importOriginal => ({
  ...(await importOriginal()),
  useSocialAccess: () => ({ commentInboxes: computed(() => state.inboxes) }),
}));
const dispatch = vi.hoisted(() => vi.fn());
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: () => computed(() => state.google),
  useStore: () => ({ dispatch }),
}));
vi.mock('dashboard/api/crmAiActionApprovals', () => ({
  default: { get: vi.fn(), approve: vi.fn(), reject: vi.fn() },
}));
vi.mock('dashboard/api/googleBusinessReviews', () => ({
  default: { get: vi.fn() },
}));
vi.mock('dashboard/api/instagramComments', () => ({
  default: { get: vi.fn() },
}));
vi.mock('../../activityLog/components/AiTeamActivityList.vue', () => reused(0));
vi.mock('../../crm/aiAgents/components/CrmKnowledgeSuggestions.vue', () =>
  reused(3)
);
vi.mock('../../googleBusiness/components/ReviewCard.vue', () => ({
  default: {
    props: ['review', 'canReply'],
    emits: ['sent', 'changed'],
    template: `<button data-testid="review" @click="$emit('sent', { ...review, awaiting_reply: false })">{{ review.comment }}</button>`,
  },
}));
vi.mock('../../instagramComments/components/AiSuggestion.vue', () => ({
  default: {
    props: ['commentId', 'ai', 'canDecide'],
    emits: ['decided', 'refused'],
    template: `<button data-testid="suggestion" @click="$emit('decided')">{{ ai.suggestion }}</button>`,
  },
}));

const approval = {
  id: 7,
  status: 'pending',
  label: 'Marcar horário',
  arguments: { dia: '2027-01-05', pessoas: 2 },
  agent_name: 'Luna',
  conversation_display_id: 41,
  expires_at: '2027-01-02T12:00:00Z',
};

const mountPage = async () => {
  const wrapper = mount(NeedsYouDecide, {
    global: { stubs: { RouterLink: RouterLinkStub, Spinner: true } },
  });
  await flushPromises();
  return wrapper;
};
const group = (wrapper, key) =>
  wrapper.find(`[data-testid="needs-you-${key}"]`);

beforeEach(() => {
  dispatch.mockClear();
  state.can = ['ai_agent_manage', 'attendance_view', 'conversation_reply'];
  state.team = true;
  state.google = true;
  state.inboxes = [{ id: 3, name: 'Loja' }];
  CrmAiActionApprovalsAPI.get.mockResolvedValue({
    data: { payload: [approval], meta: { count: 1 } },
  });
  GoogleBusinessReviewsAPI.get.mockResolvedValue({
    data: {
      payload: [{ id: 5, comment: 'Ótimo', awaiting_reply: true }],
      meta: { next_page: 2, profiles: [] },
    },
  });
  InstagramCommentsAPI.get.mockImplementation(({ filter }) =>
    Promise.resolve({
      data: {
        payload:
          filter === 'suggested'
            ? [
                {
                  id: 9,
                  username: 'cliente',
                  text: 'Qual o valor?',
                  commented_at: 1,
                  ai: { suggestion: 'Olá!' },
                  post: { id: 2 },
                  replies: [],
                },
              ]
            : [],
        meta: { next_page: null },
      },
    })
  );
});

describe('NeedsYouDecide', () => {
  it('groups by kind what waits for a decision and hides the empty groups', async () => {
    const wrapper = await mountPage();

    const shown = key => group(wrapper, key).isVisible();
    expect(
      ['approvals', 'comments', 'reviews', 'knowledge'].map(shown)
    ).toEqual([true, true, true, true]);
    expect(group(wrapper, 'team').attributes('style')).toContain('none');

    expect(group(wrapper, 'approvals').text()).toContain('Marcar horário');
    expect(group(wrapper, 'approvals').text()).toContain('pessoas:');
    // Who asks for help is the tab Aguardando orientação, not a group here.
    expect(group(wrapper, 'help').exists()).toBe(false);
    expect(group(wrapper, 'comments').text()).toContain('Qual o valor?');
    expect(group(wrapper, 'reviews').text()).toContain('1+');
    expect(wrapper.text()).not.toContain('Nada para decidir agora.');
  });

  it('asks only what the role of the person allows', async () => {
    state.can = [];
    state.team = false;

    const wrapper = await mountPage();

    expect(CrmAiActionApprovalsAPI.get).not.toHaveBeenCalled();
    expect(InstagramCommentsAPI.get).not.toHaveBeenCalled();
    expect(GoogleBusinessReviewsAPI.get).not.toHaveBeenCalled();
    expect(wrapper.text()).toContain('Nada para decidir agora.');
  });

  it('does not say it is clear under an alert of the page', async () => {
    state.can = [];
    state.team = false;

    const wrapper = mount(NeedsYouDecide, {
      props: { hasAlerts: true },
      global: { stubs: { RouterLink: RouterLinkStub, Spinner: true } },
    });
    await flushPromises();

    expect(wrapper.text()).not.toContain('Nada para decidir agora.');
  });

  it('runs an approved action and takes it off the list', async () => {
    CrmAiActionApprovalsAPI.approve.mockResolvedValue({
      data: { payload: { ...approval, status: 'done' } },
    });
    const wrapper = await mountPage();

    await wrapper.find('[data-testid="needs-you-approve"]').trigger('click');
    await flushPromises();

    expect(CrmAiActionApprovalsAPI.approve).toHaveBeenCalledWith(7);
    expect(group(wrapper, 'approvals').attributes('style')).toContain('none');
    // The numbers of the menu and of the tab are read again.
    expect(dispatch).toHaveBeenCalledWith('crmAlerts/fetchSummary');
  });

  it('takes a comment and a review off once they were answered', async () => {
    const wrapper = await mountPage();

    await wrapper.find('[data-testid="suggestion"]').trigger('click');
    await wrapper.find('[data-testid="review"]').trigger('click');

    expect(group(wrapper, 'comments').attributes('style')).toContain('none');
    expect(wrapper.find('[data-testid="review"]').exists()).toBe(false);
  });

  it('names the page of a Facebook comment without author and links to it', async () => {
    const url = 'https://www.facebook.com/1/posts/2?comment_id=3';
    InstagramCommentsAPI.get.mockResolvedValue({
      data: {
        payload: [
          {
            id: 11,
            username: null,
            unnamed_by_facebook: true,
            inbox_name: 'Facebook (Loja Azul)',
            url,
            text: 'Tem vaga?',
            commented_at: 1,
            needs_you: true,
            post: { id: 2 },
            replies: [],
          },
        ],
        meta: { next_page: null },
      },
    });

    const wrapper = await mountPage();

    const card = group(wrapper, 'comments');
    expect(card.text()).toContain('Nome não informado pelo Facebook');
    expect(card.text()).toContain('Facebook (Loja Azul)');
    const link = card.find('[data-testid="needs-you-open-facebook"]');
    expect(link.text()).toBe('Ver no Facebook');
    expect(link.attributes('href')).toBe(url);
    expect(link.attributes('target')).toBe('_blank');
  });

  it('keeps a group that could not be read, with the other ones', async () => {
    GoogleBusinessReviewsAPI.get.mockRejectedValue(new Error('offline'));

    const wrapper = await mountPage();

    expect(group(wrapper, 'reviews').text()).toContain(
      'Não foi possível carregar este grupo.'
    );
    expect(group(wrapper, 'approvals').isVisible()).toBe(true);
  });
});

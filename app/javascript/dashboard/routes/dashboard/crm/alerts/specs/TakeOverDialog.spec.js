import { mount } from '@vue/test-utils';
import TakeOverDialog from '../TakeOverDialog.vue';

const rule = vi.hoisted(() => ({ isOn: true }));
vi.mock('dashboard/composables/useAttendanceWindows', () => ({
  useAttendanceWindows: () => ({ isRuleOn: () => rule.isOn }),
}));
const dialog = vi.hoisted(() => ({ open: vi.fn(), close: vi.fn() }));
vi.mock('dashboard/components-next/dialog/Dialog.vue', () => ({
  default: {
    props: ['title'],
    emits: ['confirm'],
    methods: dialog,
    template:
      '<form @submit.prevent="$emit(\'confirm\')"><h3>{{ title }}</h3><slot name="description" /><slot /><slot name="footer" /></form>',
  },
}));

const K = 'CRM_AI_AGENTS.TAKE_OVER';
const byId = (wrapper, id) => wrapper.find(`[data-testid="${id}"]`);
const mountOpen = async target => {
  const wrapper = mount(TakeOverDialog);
  wrapper.vm.open({ conversationId: 42, needsGuidance: true, ...target });
  await wrapper.vm.$nextTick();
  return wrapper;
};
const benefitsOf = wrapper =>
  wrapper
    .findAll('[data-testid="take-over-benefit"]')
    .map(benefit => benefit.text());

describe('Assumir em vez de devolver para a IA', () => {
  beforeEach(() => vi.clearAllMocks());

  it('shows the doubt and why it is worth giving it back', async () => {
    const wrapper = await mountOpen({ question: 'Pergunta fictícia?' });

    expect(dialog.open).toHaveBeenCalled();
    expect(byId(wrapper, 'pending-question-text').text()).toBe(
      'Pergunta fictícia?'
    );
    expect(byId(wrapper, 'take-over-description').text()).toBe(
      `${K}.DESCRIPTION`
    );
    expect(benefitsOf(wrapper)).toEqual([
      `${K}.BENEFIT_GUIDANCE`,
      `${K}.BENEFIT_TIME`,
      `${K}.BENEFIT_KNOWLEDGE`,
    ]);
  });

  it('promises no guidance when the AI goes on by itself', async () => {
    const wrapper = await mountOpen({ needsGuidance: false });

    expect(byId(wrapper, 'pending-question').exists()).toBe(false);
    expect(benefitsOf(wrapper)).toEqual([
      `${K}.BENEFIT_DIRECT`,
      `${K}.BENEFIT_TIME`,
    ]);
  });

  it.each([
    [{ untilResolved: true }, 'TITLE', 'DESCRIPTION_UNTIL_RESOLVED'],
    [
      { takesCase: true, untilResolved: true },
      'TITLE_CASE',
      'DESCRIPTION_CASE',
    ],
  ])('says what happens after it is taken: %o', async (target, title, text) => {
    const wrapper = await mountOpen(target);

    expect(wrapper.get('h3').text()).toBe(`${K}.${title}`);
    expect(byId(wrapper, 'take-over-description').text()).toBe(`${K}.${text}`);
  });

  it.each([
    ['only the assignee answers', true, {}, true],
    ['everyone answers', false, {}, false],
    ['what is taken is a case', true, { takesCase: true }, false],
  ])(
    'warns that there is no way out when %s',
    async (_, isOn, target, says) => {
      rule.isOn = isOn;
      const wrapper = await mountOpen(target);
      rule.isOn = true;

      expect(byId(wrapper, 'attendance-points').exists()).toBe(says);
    }
  );

  it('gives it back as the main action and takes it only when asked', async () => {
    const wrapper = await mountOpen();
    expect(byId(wrapper, 'take-over-give-back').attributes('type')).toBe(
      'submit'
    );

    await byId(wrapper, 'take-over-cancel').trigger('click');
    expect(wrapper.emitted()).not.toHaveProperty('take');
    await byId(wrapper, 'take-over-confirm').trigger('click');
    expect(wrapper.emitted('take')).toHaveLength(1);
    expect(wrapper.emitted('giveBack')).toBeUndefined();

    await wrapper.get('form').trigger('submit');
    expect(wrapper.emitted('giveBack')).toHaveLength(1);
    expect(dialog.close).toHaveBeenCalledTimes(3);
  });
});

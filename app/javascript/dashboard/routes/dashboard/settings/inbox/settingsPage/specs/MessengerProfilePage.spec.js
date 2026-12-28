import { mount, flushPromises } from '@vue/test-utils';
import MessengerProfilePage from '../MessengerProfilePage.vue';
import FacebookReauthorize from '../../facebook/Reauthorize.vue';
import InboxesAPI from 'dashboard/api/inboxes';

const { alert } = vi.hoisted(() => ({ alert: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/api/inboxes', () => ({
  default: { getMessengerProfile: vi.fn(), updateMessengerProfile: vi.fn() },
}));

const off = { enabled: false, greeting: '', questions: [], menu: [] };
const saved = {
  enabled: true,
  greeting: 'Oi!',
  questions: ['Qual o horário?'],
  menu: [{ title: 'Ver planos', url: null }],
};

const mountPage = async (profile = off) => {
  InboxesAPI.getMessengerProfile.mockResolvedValue({
    data: { payload: profile },
  });
  const wrapper = mount(MessengerProfilePage, {
    props: { inbox: { id: 9 } },
    global: { stubs: { FacebookReauthorize: true } },
  });
  await flushPromises();
  return wrapper;
};
const find = (wrapper, id) => wrapper.find(`[data-testid="${id}"]`);
const findAll = (wrapper, id) => wrapper.findAll(`[data-testid="${id}"]`);
const submit = async wrapper => {
  await find(wrapper, 'messenger-profile').trigger('submit');
  await flushPromises();
};

describe('MessengerProfilePage', () => {
  beforeEach(() => vi.clearAllMocks());

  it('starts off, without rows, and changes nothing until it is saved', async () => {
    const wrapper = await mountPage();

    expect(
      find(wrapper, 'messenger-profile-enabled').attributes('aria-checked')
    ).toBe('false');
    expect(findAll(wrapper, 'messenger-question')).toHaveLength(0);

    await find(wrapper, 'messenger-profile-enabled').trigger('click');
    expect(InboxesAPI.updateMessengerProfile).not.toHaveBeenCalled();
  });

  it('saves the questions and the menu', async () => {
    const wrapper = await mountPage(saved);
    InboxesAPI.updateMessengerProfile.mockResolvedValue({
      data: { payload: saved },
    });

    await find(wrapper, 'messenger-add-question').trigger('click');
    await findAll(wrapper, 'messenger-question')[1]
      .find('input')
      .setValue('Onde fica?');
    await find(wrapper, 'messenger-menu-item')
      .find('input[type="url"]')
      .setValue('https://loja.example.com');
    await submit(wrapper);

    expect(InboxesAPI.updateMessengerProfile).toHaveBeenCalledWith(9, {
      enabled: true,
      greeting: 'Oi!',
      questions: ['Qual o horário?', 'Onde fica?'],
      menu: [{ title: 'Ver planos', url: 'https://loja.example.com' }],
    });
    expect(alert).toHaveBeenCalledWith('MESSENGER_PROFILE.SAVED_ON');
  });

  it('stops offering rows at the limit of Messenger', async () => {
    const wrapper = await mountPage({
      ...saved,
      questions: ['a', 'b', 'c', 'd'],
    });

    expect(find(wrapper, 'messenger-add-question').exists()).toBe(false);
    expect(find(wrapper, 'messenger-add-menu').exists()).toBe(true);
  });

  it('shows why it was not saved, keeps what was typed and offers to reconnect', async () => {
    const wrapper = await mountPage(saved);
    const refuse = data =>
      InboxesAPI.updateMessengerProfile.mockRejectedValueOnce({
        response: { data },
      });

    refuse({ message: 'Cada pergunta pronta pode ter até 80 caracteres.' });
    await submit(wrapper);
    expect(find(wrapper, 'messenger-profile-error').text()).toContain('80');
    expect(wrapper.findComponent(FacebookReauthorize).exists()).toBe(false);

    refuse({ message: 'O Facebook desconectou esta Página.', reconnect: true });
    await submit(wrapper);
    expect(
      wrapper.findComponent(FacebookReauthorize).attributes('description')
    ).toBe('O Facebook desconectou esta Página.');
    expect(findAll(wrapper, 'messenger-profile-error')).toHaveLength(1);
    expect(findAll(wrapper, 'messenger-question')).toHaveLength(1);
    expect(alert).not.toHaveBeenCalled();
  });

  it('opens who answers the taps', async () => {
    const wrapper = await mountPage();
    await find(wrapper, 'messenger-who-answers').trigger('click');
    expect(wrapper.emitted('openWhoAnswers')).toHaveLength(1);
  });

  it('offers to load again when the settings do not come', async () => {
    InboxesAPI.getMessengerProfile.mockRejectedValueOnce(new Error('x'));
    const wrapper = mount(MessengerProfilePage, {
      props: { inbox: { id: 9 } },
    });
    await flushPromises();

    expect(find(wrapper, 'messenger-profile').exists()).toBe(false);
    expect(wrapper.find('[role="alert"]').text()).toContain(
      'MESSENGER_PROFILE.LOAD_ERROR'
    );
  });
});

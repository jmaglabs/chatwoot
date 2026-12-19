import { flushPromises, mount } from '@vue/test-utils';
import { h } from 'vue';
import InboxHealthAPI from 'dashboard/api/inboxHealth';
import Avatar from 'next/avatar/Avatar.vue';
import WhatsappBusinessProfileDialog from '../WhatsappBusinessProfileDialog.vue';

const { useAlert, close } = vi.hoisted(() => ({
  useAlert: vi.fn(),
  close: vi.fn(),
}));

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));
vi.mock('dashboard/composables', () => ({ useAlert }));
vi.mock('dashboard/api/inboxHealth', () => ({
  default: { updateBusinessProfile: vi.fn() },
}));

const KEY = 'INBOX_MGMT.ACCOUNT_HEALTH.BUSINESS_PROFILE.EDIT';
const PROFILE = {
  about: 'Hello',
  description: 'A shop',
  address: 'Example street, 1',
  email: 'hello@example.com',
  websites: ['https://example.com'],
  vertical: 'UNDEFINED',
  profile_picture_url: 'https://example.com/old.png',
};

const DialogStub = {
  props: ['disableConfirmButton', 'isLoading'],
  emits: ['confirm'],
  setup(_, { expose, slots, emit }) {
    expose({ open: () => {}, close });
    return () =>
      h('form', { onSubmit: () => emit('confirm') }, slots.default());
  },
};

describe('WhatsappBusinessProfileDialog', () => {
  let wrapper;

  const answer = (data = {}) => ({
    data: { saved: [], failed: [], business_profile: PROFILE, ...data },
  });
  const field = name => wrapper.find(`#whatsapp-profile-${name}`);
  const sent = (call = 0) => [
    ...InboxHealthAPI.updateBusinessProfile.mock.calls[call][1].entries(),
  ];
  const save = async () => {
    await wrapper.find('form').trigger('submit');
    await flushPromises();
  };
  const choose = async file => {
    const input = wrapper.find('input[type="file"]');
    Object.defineProperty(input.element, 'files', {
      value: [file],
      configurable: true,
    });
    await input.trigger('change');
  };
  const png = () => new File(['png'], 'photo.png', { type: 'image/png' });

  beforeEach(async () => {
    vi.clearAllMocks();
    URL.createObjectURL = vi.fn(() => 'blob:preview');
    URL.revokeObjectURL = vi.fn();
    wrapper = mount(WhatsappBusinessProfileDialog, {
      props: { inboxId: 7, profile: PROFILE, displayName: 'Example Shop' },
      global: { stubs: { Dialog: DialogStub, Avatar: true } },
    });
    wrapper.vm.open();
    await wrapper.vm.$nextTick();
  });

  it('loads the profile and has nothing to save until a field changes', async () => {
    expect(field('about').element.value).toBe('Hello');
    expect(field('websites').element.value).toBe('https://example.com');
    expect(field('vertical').element.value).toBe('');
    expect(
      wrapper.findComponent(DialogStub).props('disableConfirmButton')
    ).toBe(true);

    await field('about').setValue('  Hello ');
    await save();

    expect(InboxHealthAPI.updateBusinessProfile).not.toHaveBeenCalled();
  });

  it('shows its own warning for an invalid email, not the one of the browser', async () => {
    await field('email').setValue('hello');
    const invalid = new Event('invalid', { cancelable: true });
    field('email').element.dispatchEvent(invalid);
    await wrapper.vm.$nextTick();

    expect(invalid.defaultPrevented).toBe(true);
    expect(wrapper.text()).toContain(`${KEY}.EMAIL_ERROR`);

    await field('email').setValue('hello@example.com');
    expect(wrapper.text()).not.toContain(`${KEY}.EMAIL_ERROR`);
  });

  it('sends only the changed fields and gives back the profile Meta returned', async () => {
    const profile = { ...PROFILE, about: 'New' };
    InboxHealthAPI.updateBusinessProfile.mockResolvedValue(
      answer({ saved: ['about', 'vertical'], business_profile: profile })
    );
    await field('about').setValue('New ');
    await field('vertical').setValue('RETAIL');
    await save();

    expect(InboxHealthAPI.updateBusinessProfile).toHaveBeenCalledTimes(1);
    expect(sent()).toEqual([
      ['about', 'New'],
      ['vertical', 'RETAIL'],
    ]);
    expect(wrapper.emitted('updated')).toEqual([[profile]]);
    expect(useAlert).toHaveBeenCalledWith(`${KEY}.SUCCESS`);
    expect(close).toHaveBeenCalled();
  });

  it('warns before clearing a field and sends it empty', async () => {
    InboxHealthAPI.updateBusinessProfile.mockResolvedValue(
      answer({ saved: ['description', 'websites'] })
    );
    await field('description').setValue('');
    await field('websites').setValue(' \n');
    expect(wrapper.text().split(`${KEY}.WILL_BE_CLEARED`)).toHaveLength(3);
    await save();

    expect(sent()).toEqual([
      ['description', ''],
      ['websites[]', ''],
    ]);
  });

  it('sends one item per website', async () => {
    InboxHealthAPI.updateBusinessProfile.mockResolvedValue(
      answer({ saved: ['websites'] })
    );
    await field('websites').setValue('https://a.example\n\n https://b.example');
    await save();

    expect(sent()).toEqual([
      ['websites[]', 'https://a.example'],
      ['websites[]', 'https://b.example'],
    ]);
  });

  it('shows the photo before saving, and can undo it', async () => {
    await choose(png());
    expect(wrapper.findComponent(Avatar).props('src')).toBe('blob:preview');
    expect(InboxHealthAPI.updateBusinessProfile).not.toHaveBeenCalled();

    await wrapper
      .findAll('button')
      .find(button => button.text() === `${KEY}.UNDO_PICTURE`)
      .trigger('click');

    expect(wrapper.findComponent(Avatar).props('src')).toBe(
      PROFILE.profile_picture_url
    );
    expect(URL.revokeObjectURL).toHaveBeenCalledWith('blob:preview');
  });

  it('refuses a file that is not JPG or PNG, or is too large', async () => {
    await choose(new File(['gif'], 'photo.gif', { type: 'image/gif' }));
    expect(wrapper.text()).toContain(`${KEY}.PICTURE_TYPE_ERROR`);

    const large = png();
    Object.defineProperty(large, 'size', { value: 5 * 1024 * 1024 + 1 });
    await choose(large);
    expect(wrapper.text()).toContain(`${KEY}.PICTURE_SIZE_ERROR`);
    expect(URL.createObjectURL).not.toHaveBeenCalled();
  });

  it('keeps the saved texts when the photo fails, and tries only the photo again', async () => {
    InboxHealthAPI.updateBusinessProfile
      .mockResolvedValueOnce(
        answer({
          saved: ['about'],
          business_profile: { ...PROFILE, about: 'New' },
        })
      )
      .mockRejectedValueOnce(new Error('timeout'));
    await field('about').setValue('New');
    const photo = png();
    await choose(photo);
    await save();

    expect(sent(0)).toEqual([['about', 'New']]);
    expect(sent(1)).toEqual([['picture', photo]]);
    const alert = wrapper.find('[role="alert"]').text();
    expect(alert).toContain(`${KEY}.SAVED ${KEY}.FIELDS.ABOUT`);
    expect(alert).toContain(`${KEY}.FIELDS.PICTURE: ${KEY}.REQUEST_ERROR`);
    expect(wrapper.emitted('updated')).toHaveLength(1);
    expect(close).not.toHaveBeenCalled();

    InboxHealthAPI.updateBusinessProfile.mockResolvedValueOnce(
      answer({ saved: ['picture'] })
    );
    await save();
    expect(InboxHealthAPI.updateBusinessProfile).toHaveBeenCalledTimes(3);
    expect(sent(2)).toEqual([['picture', photo]]);
    expect(close).toHaveBeenCalled();
  });

  it('shows the reason of a refused field and keeps what was typed', async () => {
    InboxHealthAPI.updateBusinessProfile.mockResolvedValue(
      answer({
        saved: ['email'],
        failed: [{ field: 'about', message: 'Too long' }],
      })
    );
    await field('about').setValue('A very long text');
    await field('email').setValue('new@example.com');
    await save();

    expect(wrapper.find('[role="alert"]').text()).toContain('Too long');
    expect(field('about').element.value).toBe('A very long text');
    // What Meta returned, not what was typed.
    expect(field('email').element.value).toBe(PROFILE.email);
  });

  it('says when it was saved but Meta did not return the profile', async () => {
    InboxHealthAPI.updateBusinessProfile.mockResolvedValue(
      answer({ saved: ['about'], business_profile: null })
    );
    await field('about').setValue('New');
    await save();

    expect(useAlert).toHaveBeenCalledWith(`${KEY}.SUCCESS_NOT_READ`);
    expect(wrapper.emitted('updated')).toBeUndefined();
  });
});

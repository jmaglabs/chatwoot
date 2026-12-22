import { flushPromises, mount } from '@vue/test-utils';
import { nextTick, reactive, ref } from 'vue';
import TwilioVoiceCallsAPI from 'dashboard/api/twilioVoiceCalls';
import { openTwilioDialer } from 'dashboard/composables/useTwilioDialer';
import TwilioDialerDialog from './TwilioDialerDialog.vue';

// No real call: the API and the call composable are fakes.
vi.mock('dashboard/api/twilioVoiceCalls', () => ({
  default: { preflight: vi.fn(), hangup: vi.fn() },
}));
vi.mock('vue-i18n', async () => {
  const { ref: vueRef } = await import('vue');
  return {
    useI18n: () => ({
      t: (key, params) => (params ? `${key} ${JSON.stringify(params)}` : key),
      locale: vueRef('pt_BR'),
    }),
  };
});
vi.mock('dashboard/composables/store', async () => {
  const { ref: vueRef } = await import('vue');
  return { useMapGetter: () => vueRef([]) };
});
const { isDialerOn } = vi.hoisted(() => ({ isDialerOn: { ref: null } }));
vi.mock('dashboard/composables/usePolicy', async () => {
  const { ref: vueRef } = await import('vue');
  isDialerOn.ref = vueRef(true);
  return { usePolicy: () => ({ shouldShow: () => isDialerOn.ref.value }) };
});
vi.mock('@chatwoot/utils', async importOriginal => ({
  ...(await importOriginal()),
  // Runs the preflight at once instead of after the typing pause.
  debounce: fn => fn,
}));

const mockState = reactive({ active: null, dialError: '' });
const mockDial = vi.fn();
const mockOrigins = ref([]);
const mockLoadOrigins = vi.fn();
vi.mock('dashboard/composables/useTwilioVoiceCall', async importOriginal => ({
  ...(await importOriginal()),
  useTwilioVoiceCall: () => ({ state: mockState, dial: mockDial }),
  useTwilioVoiceOrigins: () => ({
    origins: mockOrigins,
    loadOrigins: mockLoadOrigins,
  }),
}));

// Fictitious inboxes and numbers only.
const ORIGINS = [
  { id: 3, name: 'Comercial', phone_number: '+5511900000001' },
  { id: 4, name: 'Suporte', phone_number: '+5511900000002' },
];
const allowed = {
  data: { blocked_reason: null, number: '+5511977776666', live_call: null },
};

const open = vi.fn();
const close = vi.fn();
// The real one needs a browser <dialog>. Enter in a field submits its form.
const Dialog = {
  emits: ['confirm', 'close'],
  data: () => ({ isOpen: false }),
  methods: {
    open() {
      open();
      this.isOpen = true;
    },
    close() {
      close();
      this.isOpen = false;
      this.$emit('close');
    },
  },
  template: `<form @submit.prevent="$emit('confirm')">
    <template v-if="isOpen"><slot /><slot name="footer" /></template>
  </form>`,
};

describe('TwilioDialerDialog', () => {
  let wrapper;
  const find = id => wrapper.find(`[data-test-id="${id}"]`);
  const isOpen = () => find('twilio-dialer').exists();
  const numberTyped = () => find('twilio-dialer-number').element.value;
  const countryPicked = () => find('twilio-dialer-country').element.value;
  const pickCountry = async id => {
    await find('twilio-dialer-country').setValue(id);
    await flushPromises();
  };
  const status = () => find('twilio-dialer-status').text();
  const ask = async request => {
    openTwilioDialer(request);
    await flushPromises();
  };
  const typeNumber = async value => {
    await find('twilio-dialer-number').setValue(value);
    await flushPromises();
  };
  const call = async () => {
    await wrapper.find('form').trigger('submit');
    await flushPromises();
  };
  const mountDialog = () => {
    wrapper = mount(TwilioDialerDialog, {
      global: { stubs: { Dialog } },
      attachTo: document.body,
    });
  };

  beforeEach(() => {
    vi.clearAllMocks();
    isDialerOn.ref.value = true;
    Object.assign(mockState, { active: null, dialError: '' });
    mockOrigins.value = ORIGINS;
    mockLoadOrigins.mockResolvedValue();
    mockDial.mockResolvedValue(true);
    // The server answers with the number it would call.
    TwilioVoiceCallsAPI.preflight.mockImplementation(async ({ to }) => ({
      data: { ...allowed.data, number: to },
    }));
    TwilioVoiceCallsAPI.hangup.mockResolvedValue({ data: {} });
    mountDialog();
  });
  afterEach(() => wrapper.unmount());

  it('opens when asked, with the cursor in the number', async () => {
    expect(isOpen()).toBe(false);
    await ask();
    expect(isOpen()).toBe(true);
    expect(document.activeElement).toBe(find('twilio-dialer-number').element);
    expect(find('twilio-dialer-call').attributes('disabled')).toBeDefined();
  });

  it('scrolls on a short screen, so the call button is never out of reach', () => {
    expect(wrapper.find('form').attributes()).toHaveProperty('overflow-y-auto');
  });

  it('opens what was asked before the app was ready', async () => {
    wrapper.unmount();
    isDialerOn.ref.value = false;
    openTwilioDialer();
    mountDialog();
    await flushPromises();
    expect(isOpen()).toBe(false);
    isDialerOn.ref.value = true;
    await flushPromises();
    expect(isOpen()).toBe(true);
    isDialerOn.ref.value = false;
    await nextTick();
    expect(isOpen()).toBe(false);
  });

  it('tells who has no voice inbox that they cannot call', async () => {
    mockOrigins.value = [];
    await ask();
    expect(find('twilio-dialer-empty').exists()).toBe(true);
    expect(find('twilio-dialer-call').exists()).toBe(false);
  });

  it('writes the number of the only inbox once', async () => {
    mockOrigins.value = [
      { id: 3, name: '+5511900000001', phone_number: '+5511900000001' },
    ];
    await ask();
    expect(find('twilio-dialer-origin').exists()).toBe(false);
    expect(find('twilio-dialer-from').text()).toBe(
      'TWILIO_VOICE_CALL.DIALER.FROM {"origin":"+5511900000001"}'
    );
    mockOrigins.value = [ORIGINS[0]];
    await nextTick();
    expect(find('twilio-dialer-from').text()).toContain(
      'Comercial (+5511900000001)'
    );
  });

  it('types with the keypad, checks the number and calls from the chosen inbox', async () => {
    await ask();
    // A pasted number with + sets the country and keeps the rest.
    await typeNumber('+55 (11) 97777-6666');
    expect(countryPicked()).toBe('BR');
    expect(numberTyped()).toBe('11977776666');
    await find('twilio-dialpad-1').trigger('click');
    expect(numberTyped()).toBe('119777766661');
    await find('twilio-dialer-backspace').trigger('click');
    await flushPromises();
    expect(TwilioVoiceCallsAPI.preflight).toHaveBeenLastCalledWith({
      inboxId: 3,
      to: '+5511977776666',
    });

    await find('twilio-dialer-origin').setValue(4);
    await flushPromises();
    await call();
    expect(mockDial).toHaveBeenCalledWith({
      inboxId: 4,
      to: '+5511977776666',
      inboxName: 'Suporte',
    });
    expect(isOpen()).toBe(false);
  });

  it('opens filled in to call back, without dialing', async () => {
    await ask({ inboxId: 4, number: '+5511977776666' });
    expect(countryPicked()).toBe('BR');
    expect(numberTyped()).toBe('11977776666');
    expect(find('twilio-dialer-origin').element.value).toBe('4');
    expect(mockDial).not.toHaveBeenCalled();
  });

  it('shows why the server blocks the number and does not call', async () => {
    TwilioVoiceCallsAPI.preflight.mockResolvedValue({
      data: { blocked_reason: 'outside_hours', number: '+5511977776666' },
    });
    await ask({ number: '5511977776666' });
    expect(status()).toBe('TWILIO_VOICE_CALL.OUTBOUND.BLOCKED.outside_hours');
    await call();
    expect(mockDial).not.toHaveBeenCalled();
    expect(isOpen()).toBe(true);
  });

  it('does not check short numbers or call while another call is live', async () => {
    await ask();
    await typeNumber('1234');
    expect(TwilioVoiceCallsAPI.preflight).not.toHaveBeenCalled();
    mockState.active = { phase: 'in_call' };
    await typeNumber('5511977776666');
    expect(status()).toBe('TWILIO_VOICE_CALL.OUTBOUND.CALL_IN_PROGRESS');
    await call();
    expect(mockDial).not.toHaveBeenCalled();
  });

  describe('a call of the agent that is not in this tab', () => {
    // Fictitious contact and number.
    const liveCall = {
      id: 31,
      status: 'dialing',
      to_number: '+5511900000099',
      contact: { name: 'Contato Teste' },
    };
    const lineBusy = { data: { ...allowed.data, live_call: liveCall } };

    afterEach(() => vi.useRealTimers());

    it('says with whom and ends it with "Encerrar ligação"', async () => {
      TwilioVoiceCallsAPI.preflight.mockResolvedValue(lineBusy);
      await ask({ number: '5511977776666' });
      expect(status()).toBe(
        'TWILIO_VOICE_CALL.DIALER.CALL_IN_PROGRESS_WITH {"name":"Contato Teste"}'
      );
      expect(find('twilio-dialer-call').attributes('disabled')).toBeDefined();

      TwilioVoiceCallsAPI.preflight.mockResolvedValue(allowed);
      await find('twilio-dialer-end-other').trigger('click');
      await flushPromises();
      expect(TwilioVoiceCallsAPI.hangup).toHaveBeenCalledWith(31);
      expect(find('twilio-dialer-end-other').exists()).toBe(false);
      expect(status()).toBe('TWILIO_VOICE_CALL.DIALER.NUMBER_HELP');
      await call();
      expect(mockDial).toHaveBeenCalledTimes(1);
    });

    it('keeps blocking and says so when the call cannot be ended', async () => {
      TwilioVoiceCallsAPI.preflight.mockResolvedValue(lineBusy);
      TwilioVoiceCallsAPI.hangup.mockRejectedValue(new Error('offline'));
      await ask({ number: '5511977776666' });
      await find('twilio-dialer-end-other').trigger('click');
      await flushPromises();
      expect(status()).toBe('TWILIO_VOICE_CALL.DIALER.END_OTHER_ERROR');
      await call();
      expect(mockDial).not.toHaveBeenCalled();
    });

    it('frees the button by itself when that call ends', async () => {
      vi.useFakeTimers();
      TwilioVoiceCallsAPI.preflight.mockResolvedValue(lineBusy);
      await ask({ number: '5511977776666' });
      expect(find('twilio-dialer-end-other').exists()).toBe(true);

      TwilioVoiceCallsAPI.preflight.mockResolvedValue(allowed);
      await vi.advanceTimersByTimeAsync(5000);
      await flushPromises();
      expect(find('twilio-dialer-end-other').exists()).toBe(false);
      expect(find('twilio-dialer-call').attributes('disabled')).toBeUndefined();

      // Closed, it stops asking.
      find('twilio-dialer-close').trigger('click');
      TwilioVoiceCallsAPI.preflight.mockClear();
      await vi.advanceTimersByTimeAsync(20000);
      expect(TwilioVoiceCallsAPI.preflight).not.toHaveBeenCalled();
    });

    it('checks again when the call of this tab ends', async () => {
      mockState.active = { phase: 'in_call' };
      TwilioVoiceCallsAPI.preflight.mockResolvedValue(lineBusy);
      await ask({ number: '5511977776666' });
      expect(status()).toBe('TWILIO_VOICE_CALL.OUTBOUND.CALL_IN_PROGRESS');
      expect(find('twilio-dialer-end-other').exists()).toBe(false);

      TwilioVoiceCallsAPI.preflight.mockResolvedValue(allowed);
      mockState.active = null;
      await flushPromises();
      expect(status()).toBe('TWILIO_VOICE_CALL.DIALER.NUMBER_HELP');
    });
  });

  it('puts the code of the country in front of the number', async () => {
    await ask({ number: '21999990000' });
    expect(countryPicked()).toBe('BR');
    expect(TwilioVoiceCallsAPI.preflight).toHaveBeenLastCalledWith({
      inboxId: 3,
      to: '+5521999990000',
    });
    expect(status()).toBe('TWILIO_VOICE_CALL.DIALER.NUMBER_HELP');
    await call();
    expect(mockDial).toHaveBeenCalledWith(
      expect.objectContaining({ to: '+5521999990000' })
    );
  });

  it('does not call +55 55 when the code is typed again, and says what it calls', async () => {
    await ask();
    await typeNumber('5511977776666');
    expect(TwilioVoiceCallsAPI.preflight).toHaveBeenLastCalledWith({
      inboxId: 3,
      to: '+5511977776666',
    });
    expect(status()).toBe(
      'TWILIO_VOICE_CALL.DIALER.WILL_CALL {"number":"+5511977776666"}'
    );
  });

  describe('the country', () => {
    const optionText = id =>
      find('twilio-dialer-country').find(`option[value="${id}"]`).text();

    it('lists every country with its flag, name and code', async () => {
      await ask();
      const options = find('twilio-dialer-country').findAll('option');
      expect(options.length).toBeGreaterThan(200);
      expect(optionText('BR')).toBe('🇧🇷 Brasil (+55)');
      expect(optionText('PT')).toBe('🇵🇹 Portugal (+351)');
      expect(find('twilio-dialer-country-chip').text()).toContain('🇧🇷');
      expect(find('twilio-dialer-dial-code').text()).toBe('+55');
      expect(find('twilio-dialer-number').attributes('placeholder')).toMatch(
        /^\d{10,11}$/
      );
    });

    it('calls with the code of the country picked', async () => {
      await ask();
      await pickCountry('PT');
      expect(find('twilio-dialer-dial-code').text()).toBe('+351');
      await typeNumber('912345678');
      expect(TwilioVoiceCallsAPI.preflight).toHaveBeenLastCalledWith({
        inboxId: 3,
        to: '+351912345678',
      });
      expect(status()).toBe('TWILIO_VOICE_CALL.DIALER.NUMBER_HELP');
      await call();
      expect(mockDial).toHaveBeenCalledWith(
        expect.objectContaining({ to: '+351912345678' })
      );
    });

    it('checks the number again when the country changes', async () => {
      await ask({ number: '2125550100' });
      await pickCountry('US');
      expect(TwilioVoiceCallsAPI.preflight).toHaveBeenLastCalledWith({
        inboxId: 3,
        to: '+12125550100',
      });
    });

    it('drops the trunk 0 the country writes in front', async () => {
      await ask();
      await pickCountry('GB');
      await typeNumber('07911123456');
      expect(TwilioVoiceCallsAPI.preflight).toHaveBeenLastCalledWith({
        inboxId: 3,
        to: '+447911123456',
      });
      expect(status()).toBe(
        'TWILIO_VOICE_CALL.DIALER.WILL_CALL {"number":"+447911123456"}'
      );
    });

    it('starts with the country of the inbox and keeps the one picked', async () => {
      mockOrigins.value = [
        { id: 5, name: 'EUA', phone_number: '+12125550199' },
        ORIGINS[0],
      ];
      await ask();
      expect(countryPicked()).toBe('US');
      await find('twilio-dialer-origin').setValue(3);
      await flushPromises();
      expect(countryPicked()).toBe('BR');
      await pickCountry('PT');
      await find('twilio-dialer-origin').setValue(5);
      await flushPromises();
      expect(countryPicked()).toBe('PT');
    });

    it('shows the real code of countries the list writes with an area code', async () => {
      await ask();
      expect(optionText('DO')).toMatch(/\(\+1\)$/);
      expect(optionText('KY')).toMatch(/\(\+1\)$/);
      expect(optionText('KZ')).toMatch(/\(\+7\)$/);
      await pickCountry('JM');
      expect(find('twilio-dialer-dial-code').text()).toBe('+1');
    });

    it.each([
      ['+18092345678', 'DO', '8092345678'],
      ['+18765230123', 'JM', '8765230123'],
      ['+17872345678', 'PR', '7872345678'],
      ['+77710009998', 'KZ', '7710009998'],
      ['+13459491234', 'KY', '3459491234'],
    ])('keeps the area code of %s pasted with +', async (pasted, id, rest) => {
      await ask();
      await typeNumber(pasted);
      expect(countryPicked()).toBe(id);
      expect(numberTyped()).toBe(rest);
      expect(TwilioVoiceCallsAPI.preflight).toHaveBeenLastCalledWith({
        inboxId: 3,
        to: pasted,
      });
    });

    it('keeps a + typed by hand until the code names a country', async () => {
      await ask();
      await typeNumber('+');
      await typeNumber('+4');
      expect(numberTyped()).toBe('+4');
      await typeNumber('+44');
      expect(countryPicked()).toBe('GB');
      expect(numberTyped()).toBe('');
      await typeNumber('+3');
      expect(numberTyped()).toBe('+3');
      await find('twilio-dialpad-5').trigger('click');
      await find('twilio-dialpad-1').trigger('click');
      expect(countryPicked()).toBe('PT');
      expect(numberTyped()).toBe('');
      await typeNumber('+3');
      await find('twilio-dialer-backspace').trigger('click');
      expect(numberTyped()).toBe('+');
      await find('twilio-dialer-backspace').trigger('click');
      expect(numberTyped()).toBe('');
    });

    it('opens with the country of a full number to call back', async () => {
      await ask({ number: '+351912345678' });
      expect(countryPicked()).toBe('PT');
      expect(numberTyped()).toBe('912345678');
    });
  });

  it('checks again when the first check failed', async () => {
    TwilioVoiceCallsAPI.preflight.mockRejectedValue(new Error('offline'));
    await ask({ number: '5511977776666' });
    expect(status()).toBe('TWILIO_VOICE_CALL.OUTBOUND.LOAD_ERROR');
    TwilioVoiceCallsAPI.preflight.mockResolvedValue(allowed);
    await call();
    expect(mockDial).not.toHaveBeenCalled();
    expect(status()).toBe('TWILIO_VOICE_CALL.DIALER.NUMBER_HELP');
    await call();
    expect(mockDial).toHaveBeenCalledTimes(1);
  });

  it('ignores the answer for a number that changed', async () => {
    await ask();
    let answerFirst;
    TwilioVoiceCallsAPI.preflight.mockReturnValueOnce(
      new Promise(resolve => {
        answerFirst = resolve;
      })
    );
    await typeNumber('11977776666');
    await typeNumber('11977776667');
    answerFirst({ data: { blocked_reason: 'outside_hours' } });
    await flushPromises();
    expect(status()).toBe('TWILIO_VOICE_CALL.DIALER.NUMBER_HELP');
  });

  it('comes back with the number and the reason when the call fails', async () => {
    await ask({ inboxId: 4, number: '5511977776666' });
    mockDial.mockImplementation(async () => {
      mockState.dialError = 'MIC_BLOCKED';
      return false;
    });
    await call();
    expect(open).toHaveBeenCalledTimes(2);
    expect(numberTyped()).toBe('11977776666');
    expect(find('twilio-dialer-origin').element.value).toBe('4');
    expect(status()).toBe('TWILIO_VOICE_CALL.ERRORS.MIC_BLOCKED');
    await typeNumber('11977776667');
    expect(status()).toBe('TWILIO_VOICE_CALL.DIALER.NUMBER_HELP');
  });

  it('keeps the number until somebody answers', async () => {
    await ask({ number: '5511977776666' });
    await call();
    mockState.active = { phase: 'dialing' };
    await flushPromises();
    mockState.active = null;
    await ask();
    expect(numberTyped()).toBe('11977776666');

    await call();
    mockState.active = { phase: 'in_call' };
    await flushPromises();
    mockState.active = null;
    await ask();
    expect(numberTyped()).toBe('');
  });
});

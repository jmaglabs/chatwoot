<script setup>
import { computed, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import NextButton from 'dashboard/components-next/button/Button.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import TwilioVoiceMenusAPI from 'dashboard/api/twilioVoiceMenus';

// "Menu de atendimento" of a "Ligação (Twilio)" inbox (TwilioVoice::MenuSettings on the server). Off by default;
// when on, the menu answers first and the AI only comes in through a key. Outside the inbox working hours it can use
// the same menu, another menu or say a message and hang up. When nobody on the team answers, the call is missed (the
// missed call notice goes out) or the customer records a voicemail, which still ends as missed with the notice.
const props = defineProps({
  inbox: { type: Object, required: true },
});

const AFTER_HOURS = ['same', 'menu', 'message'];
const NO_ANSWER = ['missed', 'voicemail'];
const MAX_MESSAGE = 500;

const { t } = useI18n();
const store = useStore();
const { accountScopedRoute } = useAccount();

const formFromInbox = inbox => {
  const settings = inbox.menu_settings || {};
  return {
    menu_id: settings.menu_id ?? '',
    after_hours: AFTER_HOURS.includes(settings.after_hours)
      ? settings.after_hours
      : 'same',
    after_hours_menu_id: settings.after_hours_menu_id ?? '',
    after_hours_message: settings.after_hours_message || '',
    no_answer: NO_ANSWER.includes(settings.no_answer)
      ? settings.no_answer
      : 'missed',
    no_answer_message: settings.no_answer_message || '',
  };
};

const form = ref(formFromInbox(props.inbox));
const menus = ref([]);
const saving = ref(false);
const touched = ref(false);

watch(
  () => props.inbox,
  inbox => {
    form.value = formFromInbox(inbox);
    touched.value = false;
  }
);

const enabled = computed(() => form.value.menu_id !== '');
const menusRoute = computed(() => accountScopedRoute('settings_call_menus'));

const errors = computed(() => {
  if (!touched.value || !enabled.value) return {};
  const found = {};
  if (
    form.value.after_hours === 'menu' &&
    form.value.after_hours_menu_id === ''
  )
    found.after_hours_menu_id = t('CALL_MENUS.INBOX.ERRORS.AFTER_HOURS_MENU');
  if (
    form.value.after_hours === 'message' &&
    !form.value.after_hours_message.trim()
  )
    found.after_hours_message = t(
      'CALL_MENUS.INBOX.ERRORS.AFTER_HOURS_MESSAGE'
    );
  return found;
});

const fieldClass = error => [
  'w-full px-3 py-2 text-sm border rounded-lg bg-n-alpha-black2 text-n-slate-12 focus:outline-none focus:border-n-brand',
  error ? 'border-n-ruby-8' : 'border-n-weak',
];

const toId = value => (value === '' ? null : Number(value));

const params = () => ({
  menu_id: toId(form.value.menu_id),
  after_hours: form.value.after_hours,
  after_hours_menu_id:
    form.value.after_hours === 'menu'
      ? toId(form.value.after_hours_menu_id)
      : null,
  after_hours_message:
    form.value.after_hours === 'message'
      ? form.value.after_hours_message.trim()
      : '',
  no_answer: form.value.no_answer,
  no_answer_message:
    form.value.no_answer === 'voicemail'
      ? form.value.no_answer_message.trim()
      : '',
});

const loadMenus = async () => {
  try {
    const { data } = await TwilioVoiceMenusAPI.get();
    menus.value = data.payload || [];
  } catch {
    menus.value = [];
  }
};

const save = async () => {
  touched.value = true;
  if (Object.keys(errors.value).length) return;

  saving.value = true;
  try {
    await store.dispatch('inboxes/updateInbox', {
      id: props.inbox.id,
      formData: false,
      channel: { menu_settings: params() },
    });
    useAlert(t('CALL_MENUS.INBOX.SAVED'));
  } catch {
    useAlert(t('CALL_MENUS.INBOX.SAVE_ERROR'));
  } finally {
    saving.value = false;
  }
};

onMounted(loadMenus);
</script>

<template>
  <form
    class="flex flex-col gap-4"
    data-test-id="twilio-voice-menu-form"
    @submit.prevent="save"
  >
    <div class="flex flex-col gap-1">
      <h3 class="text-base font-medium text-n-slate-12">
        {{ t('CALL_MENUS.INBOX.TITLE') }}
      </h3>
      <p class="mb-0 text-sm break-words text-n-slate-11">
        {{ t('CALL_MENUS.INBOX.DESCRIPTION') }}
      </p>
    </div>

    <label class="flex flex-col gap-1 mb-0 text-sm text-n-slate-12">
      {{ t('CALL_MENUS.INBOX.MENU') }}
      <select
        v-model="form.menu_id"
        :class="fieldClass()"
        :disabled="saving"
        data-test-id="twilio-voice-menu-select"
      >
        <option value="">{{ t('CALL_MENUS.INBOX.OFF') }}</option>
        <option v-for="menu in menus" :key="menu.id" :value="menu.id">
          {{ menu.name }}
        </option>
      </select>
    </label>

    <p
      class="p-3 mb-0 text-sm break-words rounded-xl bg-n-alpha-2 text-n-slate-12"
      data-test-id="twilio-voice-menu-order"
    >
      {{
        enabled
          ? t('CALL_MENUS.INBOX.ORDER_ON')
          : t('CALL_MENUS.INBOX.ORDER_OFF')
      }}
    </p>

    <p
      v-if="!menus.length"
      class="mb-0 text-sm text-n-slate-11"
      data-test-id="twilio-voice-menu-empty"
    >
      {{ t('CALL_MENUS.INBOX.NO_MENUS') }}
    </p>

    <fieldset v-if="enabled" class="flex flex-col min-w-0 gap-2">
      <legend class="mb-1 text-sm font-medium text-n-slate-12">
        {{ t('CALL_MENUS.INBOX.AFTER_HOURS') }}
      </legend>
      <p class="mb-0 text-sm text-n-slate-11">
        {{ t('CALL_MENUS.INBOX.AFTER_HOURS_HELP') }}
      </p>
      <p
        v-if="!inbox.working_hours_enabled"
        class="mb-0 text-sm text-n-amber-11"
        data-test-id="twilio-voice-menu-hours-off"
      >
        {{ t('CALL_MENUS.INBOX.AFTER_HOURS_OFF') }}
      </p>
      <label
        v-for="mode in AFTER_HOURS"
        :key="mode"
        class="flex items-center gap-2 mb-0 text-sm cursor-pointer text-n-slate-12"
      >
        <input
          v-model="form.after_hours"
          type="radio"
          name="twilio-voice-menu-after-hours"
          class="!mb-0 shrink-0"
          :value="mode"
          :disabled="saving"
          :data-test-id="`twilio-voice-menu-after-hours-${mode}`"
        />
        <span class="min-w-0 break-words">
          {{ t(`CALL_MENUS.INBOX.AFTER_HOURS_OPTIONS.${mode}`) }}
        </span>
      </label>

      <label
        v-if="form.after_hours === 'menu'"
        class="flex flex-col gap-1 mt-2 mb-0 text-sm text-n-slate-12"
      >
        {{ t('CALL_MENUS.INBOX.AFTER_HOURS_MENU') }}
        <select
          v-model="form.after_hours_menu_id"
          :class="fieldClass(errors.after_hours_menu_id)"
          :disabled="saving"
          data-test-id="twilio-voice-menu-after-hours-select"
        >
          <option value="" disabled>
            {{ t('CALL_MENUS.INBOX.AFTER_HOURS_MENU_PLACEHOLDER') }}
          </option>
          <option v-for="menu in menus" :key="menu.id" :value="menu.id">
            {{ menu.name }}
          </option>
        </select>
        <span
          v-if="errors.after_hours_menu_id"
          class="text-sm text-n-ruby-11"
          role="alert"
        >
          {{ errors.after_hours_menu_id }}
        </span>
      </label>

      <div
        v-if="form.after_hours === 'message'"
        class="flex flex-col gap-1 mt-2"
      >
        <TextArea
          v-model="form.after_hours_message"
          :label="t('CALL_MENUS.INBOX.AFTER_HOURS_MESSAGE')"
          :placeholder="t('CALL_MENUS.INBOX.AFTER_HOURS_MESSAGE_PLACEHOLDER')"
          :max-length="MAX_MESSAGE"
          show-character-count
          auto-height
          :disabled="saving"
          :message="errors.after_hours_message"
          :message-type="errors.after_hours_message ? 'error' : 'info'"
          data-test-id="twilio-voice-menu-after-hours-text"
        />
        <!-- The note goes below, not in TextArea's message line: that line is cut on phones. -->
        <p class="mb-0 text-xs break-words text-n-slate-11">
          {{ t('CALL_MENUS.INBOX.AFTER_HOURS_MESSAGE_NOTE') }}
        </p>
      </div>
    </fieldset>

    <fieldset
      v-if="enabled"
      class="flex flex-col min-w-0 gap-2"
      data-test-id="twilio-voice-menu-no-answer"
    >
      <legend class="mb-1 text-sm font-medium text-n-slate-12">
        {{ t('CALL_MENUS.INBOX.NO_ANSWER') }}
      </legend>
      <p class="mb-0 text-sm break-words text-n-slate-11">
        {{ t('CALL_MENUS.INBOX.NO_ANSWER_HELP') }}
      </p>
      <label
        v-for="mode in NO_ANSWER"
        :key="mode"
        class="flex items-center gap-2 mb-0 text-sm cursor-pointer text-n-slate-12"
      >
        <input
          v-model="form.no_answer"
          type="radio"
          name="twilio-voice-menu-no-answer"
          class="!mb-0 shrink-0"
          :value="mode"
          :disabled="saving"
          :data-test-id="`twilio-voice-menu-no-answer-${mode}`"
        />
        <span class="min-w-0 break-words">
          {{ t(`CALL_MENUS.INBOX.NO_ANSWER_OPTIONS.${mode}`) }}
        </span>
      </label>

      <div
        v-if="form.no_answer === 'voicemail'"
        class="flex flex-col gap-1 mt-2"
      >
        <TextArea
          v-model="form.no_answer_message"
          :label="t('CALL_MENUS.INBOX.NO_ANSWER_MESSAGE')"
          :placeholder="t('CALL_MENUS.INBOX.NO_ANSWER_MESSAGE_PLACEHOLDER')"
          :max-length="MAX_MESSAGE"
          show-character-count
          auto-height
          :disabled="saving"
          data-test-id="twilio-voice-menu-no-answer-text"
        />
        <p class="mb-0 text-xs break-words text-n-slate-11">
          {{ t('CALL_MENUS.INBOX.NO_ANSWER_NOTE') }}
        </p>
      </div>
    </fieldset>

    <div class="flex flex-wrap items-center gap-3">
      <NextButton
        type="submit"
        :label="t('CALL_MENUS.INBOX.SAVE')"
        :is-loading="saving"
        :disabled="saving"
        data-test-id="twilio-voice-menu-save"
      />
      <router-link
        :to="menusRoute"
        class="text-sm font-medium text-n-brand hover:underline"
        data-test-id="twilio-voice-menu-manage"
      >
        {{ t('CALL_MENUS.INBOX.MANAGE') }}
      </router-link>
    </div>
  </form>
</template>

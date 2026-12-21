<script setup>
// Tab "Saudação e horários" of every inbox, like WhatsApp Business: the
// greeting (and when it goes again), the business hours with their message
// (WeeklyAvailability), "away now", the away periods with their message and
// whether the AI agent tells the customer that nobody of the team is there
// (InboxAutoReplies on the server). One button saves it all, so saving does
// not throw away what was typed in another section.
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'vuex';
import { useAlert } from 'dashboard/composables';
import SettingsToggleSection from 'dashboard/components-next/Settings/SettingsToggleSection.vue';
import SettingsFieldSection from 'dashboard/components-next/Settings/SettingsFieldSection.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Banner from 'dashboard/components-next/banner/Banner.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import WeeklyAvailability from './WeeklyAvailability.vue';
import { autoReplyDelivery } from '../helpers/autoReplyDelivery';

const props = defineProps({
  inbox: { type: Object, default: () => ({}) },
  showAi: { type: Boolean, default: false },
});

const MAX_MESSAGE = 1000;
const MAX_PERIODS = 20;
const RESEND_OPTIONS = [null, 1, 7, 14, 30];

const { t } = useI18n();
const store = useStore();

const greetingEnabled = ref(false);
const greetingMessage = ref('');
const greetingResendDays = ref(null);
const awayNow = ref(false);
const awayMessage = ref('');
const periods = ref([]);
const aiInforms = ref(true);
const isSaving = ref(false);
const hoursSection = ref(null);

const setDefaults = () => {
  const settings = props.inbox.auto_reply_settings || {};
  greetingEnabled.value = !!props.inbox.greeting_enabled;
  greetingMessage.value = props.inbox.greeting_message || '';
  greetingResendDays.value = settings.greeting_resend_days || null;
  awayNow.value = !!settings.away_now;
  awayMessage.value = settings.away_message || '';
  periods.value = (settings.periods || []).map(period => ({
    starts_at: period.starts_at || '',
    ends_at: period.ends_at || '',
    message: period.message || '',
  }));
  aiInforms.value = settings.ai_informs !== false;
};

watch(() => props.inbox, setDefaults, { immediate: true });

const timeZone = computed(() => props.inbox.auto_reply_time_zone || '');
// How the messages reach the customer on this channel; a voice inbox sends none.
const delivery = computed(() => autoReplyDelivery(props.inbox));
const isVoice = computed(() => delivery.value === 'VOICE');
const showAiSection = computed(() => props.showAi && !isVoice.value);

const resendOptions = computed(() =>
  RESEND_OPTIONS.map(days => ({
    value: days === null ? '' : String(days),
    label: days
      ? t('INBOX_MGMT.AUTO_MESSAGES.GREETING.RESEND_DAYS', { n: days }, days)
      : t('INBOX_MGMT.AUTO_MESSAGES.GREETING.RESEND_NEVER'),
  }))
);

const resendValue = computed({
  get: () => (greetingResendDays.value ? String(greetingResendDays.value) : ''),
  set: value => {
    greetingResendDays.value = value ? Number(value) : null;
  },
});

const periodError = period => {
  if (!period.starts_at || !period.ends_at) {
    return t('INBOX_MGMT.AUTO_MESSAGES.PERIODS.ERROR_BLANK');
  }
  if (period.ends_at <= period.starts_at) {
    return t('INBOX_MGMT.AUTO_MESSAGES.PERIODS.ERROR_ORDER');
  }
  return '';
};

const hasError = computed(
  () =>
    periods.value.some(period => periodError(period)) ||
    (greetingEnabled.value && !greetingMessage.value.trim()) ||
    awayMessage.value.length > MAX_MESSAGE ||
    !!hoursSection.value?.hasError
);

const canAddPeriod = computed(() => periods.value.length < MAX_PERIODS);

const addPeriod = () => {
  if (!canAddPeriod.value) return;
  periods.value = [
    ...periods.value,
    { starts_at: '', ends_at: '', message: '' },
  ];
};

const removePeriod = index => {
  periods.value = periods.value.filter((_, position) => position !== index);
};

const save = async () => {
  if (hasError.value) return;
  isSaving.value = true;
  try {
    await store.dispatch('inboxes/updateInbox', {
      id: props.inbox.id,
      formData: false,
      greeting_enabled: greetingEnabled.value,
      greeting_message: greetingMessage.value,
      ...(hoursSection.value?.buildPayload() || {}),
      auto_reply_settings: {
        away_now: awayNow.value,
        away_message: awayMessage.value.trim(),
        greeting_resend_days: greetingResendDays.value,
        ai_informs: aiInforms.value,
        periods: periods.value.map(period => ({
          starts_at: period.starts_at,
          ends_at: period.ends_at,
          message: period.message.trim(),
        })),
      },
      channel: {},
    });
    useAlert(t('INBOX_MGMT.AUTO_MESSAGES.SAVED'));
  } catch (error) {
    useAlert(error?.message || t('INBOX_MGMT.EDIT.API.ERROR_MESSAGE'));
  } finally {
    isSaving.value = false;
  }
};
</script>

<template>
  <form class="mx-6 flex flex-col gap-8 pb-6" @submit.prevent="save">
    <Banner
      :color="isVoice ? 'amber' : 'slate'"
      data-test-id="auto-messages-delivery"
    >
      <div class="flex items-start gap-3 text-start">
        <Icon
          :icon="isVoice ? 'i-lucide-triangle-alert' : 'i-lucide-send'"
          class="flex-shrink-0 size-4 mt-0.5"
        />
        <span class="min-w-0 break-words">
          {{ t(`INBOX_MGMT.AUTO_MESSAGES.DELIVERY.${delivery}`) }}
        </span>
      </div>
    </Banner>

    <section
      v-if="!isVoice"
      id="inbox-section-greeting"
      class="flex flex-col gap-3 scroll-mt-4"
    >
      <h3 class="text-heading-2 text-n-slate-12">
        {{ t('INBOX_MGMT.AUTO_MESSAGES.GREETING.TITLE') }}
      </h3>
      <SettingsToggleSection
        v-model="greetingEnabled"
        :header="t('INBOX_MGMT.AUTO_MESSAGES.GREETING.TOGGLE')"
        :description="t('INBOX_MGMT.AUTO_MESSAGES.GREETING.HELP')"
      >
        <template v-if="greetingEnabled" #editor>
          <div class="flex flex-col gap-3">
            <textarea
              v-model="greetingMessage"
              data-test-id="auto-messages-greeting"
              class="min-h-[5rem] w-full"
              :maxlength="MAX_MESSAGE"
              :placeholder="
                t('INBOX_MGMT.AUTO_MESSAGES.GREETING.MESSAGE_PLACEHOLDER')
              "
            />
            <label class="flex flex-col gap-1 text-body-main text-n-slate-12">
              {{ t('INBOX_MGMT.AUTO_MESSAGES.GREETING.RESEND_LABEL') }}
              <select
                v-model="resendValue"
                data-test-id="auto-messages-resend"
                class="!mb-0 max-w-full sm:max-w-xs"
              >
                <option
                  v-for="option in resendOptions"
                  :key="option.value"
                  :value="option.value"
                >
                  {{ option.label }}
                </option>
              </select>
            </label>
          </div>
        </template>
      </SettingsToggleSection>
    </section>

    <section
      id="inbox-section-business-hours"
      class="flex flex-col gap-3 scroll-mt-4"
    >
      <div class="flex flex-col gap-1">
        <h3 class="text-heading-2 text-n-slate-12">
          {{ t('INBOX_MGMT.AUTO_MESSAGES.BUSINESS_HOURS.TITLE') }}
        </h3>
        <p class="text-body-main text-n-slate-11 mb-0">
          {{ t('INBOX_MGMT.AUTO_MESSAGES.BUSINESS_HOURS.INTRO') }}
        </p>
      </div>
      <WeeklyAvailability ref="hoursSection" :inbox="inbox" />
    </section>

    <section
      v-if="!isVoice"
      id="inbox-section-away"
      class="flex flex-col gap-3 scroll-mt-4"
    >
      <h3 class="text-heading-2 text-n-slate-12">
        {{ t('INBOX_MGMT.AUTO_MESSAGES.AWAY.TITLE') }}
      </h3>
      <p class="text-body-main text-n-slate-11">
        {{ t('INBOX_MGMT.AUTO_MESSAGES.AWAY.INTRO') }}
      </p>

      <SettingsFieldSection
        :label="t('INBOX_MGMT.AUTO_MESSAGES.AWAY.MESSAGE_LABEL')"
        :help-text="t('INBOX_MGMT.AUTO_MESSAGES.AWAY.MESSAGE_HELP')"
      >
        <textarea
          v-model="awayMessage"
          data-test-id="auto-messages-away-message"
          class="!mb-0 min-h-[5rem] w-full"
          :maxlength="MAX_MESSAGE"
          :placeholder="t('INBOX_MGMT.AUTO_MESSAGES.AWAY.MESSAGE_PLACEHOLDER')"
        />
      </SettingsFieldSection>

      <SettingsToggleSection
        v-model="awayNow"
        :header="t('INBOX_MGMT.AUTO_MESSAGES.AWAY.NOW_TOGGLE')"
        :description="t('INBOX_MGMT.AUTO_MESSAGES.AWAY.NOW_HELP')"
      />

      <div
        class="flex flex-col gap-3 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak p-4"
      >
        <div class="flex flex-col gap-1">
          <span class="text-heading-3 text-n-slate-12">
            {{ t('INBOX_MGMT.AUTO_MESSAGES.PERIODS.TITLE') }}
          </span>
          <span class="text-body-main text-n-slate-11">
            {{ t('INBOX_MGMT.AUTO_MESSAGES.PERIODS.HELP', { zone: timeZone }) }}
          </span>
        </div>

        <p
          v-if="!periods.length"
          class="text-body-main text-n-slate-11"
          data-test-id="auto-messages-no-periods"
        >
          {{ t('INBOX_MGMT.AUTO_MESSAGES.PERIODS.EMPTY') }}
        </p>

        <div
          v-for="(period, index) in periods"
          :key="index"
          data-test-id="auto-messages-period"
          class="flex flex-col gap-2 rounded-lg bg-n-alpha-1 p-3"
        >
          <div class="flex flex-col gap-2 sm:flex-row sm:items-end">
            <label
              class="flex min-w-0 flex-1 flex-col gap-1 text-label-small text-n-slate-11"
            >
              {{ t('INBOX_MGMT.AUTO_MESSAGES.PERIODS.STARTS') }}
              <input
                v-model="period.starts_at"
                type="datetime-local"
                class="!mb-0 w-full"
              />
            </label>
            <label
              class="flex min-w-0 flex-1 flex-col gap-1 text-label-small text-n-slate-11"
            >
              {{ t('INBOX_MGMT.AUTO_MESSAGES.PERIODS.ENDS') }}
              <input
                v-model="period.ends_at"
                type="datetime-local"
                class="!mb-0 w-full"
              />
            </label>
            <NextButton
              type="button"
              icon="i-lucide-trash-2"
              ruby
              faded
              sm
              :label="t('INBOX_MGMT.AUTO_MESSAGES.PERIODS.REMOVE')"
              @click="removePeriod(index)"
            />
          </div>
          <label class="flex flex-col gap-1 text-label-small text-n-slate-11">
            {{ t('INBOX_MGMT.AUTO_MESSAGES.PERIODS.MESSAGE_LABEL') }}
            <input
              v-model="period.message"
              type="text"
              class="!mb-0 w-full"
              :maxlength="MAX_MESSAGE"
              :placeholder="
                t('INBOX_MGMT.AUTO_MESSAGES.PERIODS.MESSAGE_PLACEHOLDER')
              "
            />
          </label>
          <span
            v-if="periodError(period)"
            class="text-label-small text-n-ruby-11"
          >
            {{ periodError(period) }}
          </span>
        </div>

        <div>
          <NextButton
            type="button"
            icon="i-lucide-plus"
            slate
            faded
            sm
            data-test-id="auto-messages-add-period"
            :disabled="!canAddPeriod"
            :label="t('INBOX_MGMT.AUTO_MESSAGES.PERIODS.ADD')"
            @click="addPeriod"
          />
        </div>
      </div>
    </section>

    <section
      v-if="showAiSection"
      id="inbox-section-ai"
      class="flex flex-col gap-3 scroll-mt-4"
    >
      <h3 class="text-heading-2 text-n-slate-12">
        {{ t('INBOX_MGMT.AUTO_MESSAGES.AI.TITLE') }}
      </h3>
      <SettingsToggleSection
        v-model="aiInforms"
        :header="t('INBOX_MGMT.AUTO_MESSAGES.AI.TOGGLE')"
        :description="t('INBOX_MGMT.AUTO_MESSAGES.AI.HELP')"
      />
    </section>

    <div class="flex justify-end">
      <NextButton
        type="submit"
        data-test-id="auto-messages-save"
        :label="t('INBOX_MGMT.AUTO_MESSAGES.SAVE')"
        :is-loading="isSaving"
        :disabled="hasError || isSaving"
      />
    </div>
  </form>
</template>

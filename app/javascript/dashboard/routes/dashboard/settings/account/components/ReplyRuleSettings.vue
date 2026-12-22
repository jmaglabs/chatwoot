<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAlert } from 'dashboard/composables';
import {
  IDLE_CHOICES,
  idleMinutesOf,
  isReplyRuleOn,
} from 'dashboard/helper/replyRule';
import Switch from 'next/switch/Switch.vue';

// "Só o atribuído responde" and the idle time after which others take the
// conversation (Conversations::ReplyRule). On unless an administrator turns
// it off; the idle time starts off.
const { t } = useI18n();
const { currentAccount, updateAccount } = useAccount();

const isEnabled = ref(true);
const idleMinutes = ref(null);
const isSaving = ref(false);

watch(
  () => currentAccount.value?.settings,
  settings => {
    isEnabled.value = isReplyRuleOn(settings);
    idleMinutes.value = idleMinutesOf(settings);
  },
  { deep: true, immediate: true }
);

const choiceLabel = minutes => {
  if (minutes === null) return t('GENERAL_SETTINGS.FORM.REPLY_RULE.IDLE.OFF');
  if (minutes % 60 === 0) {
    return t('GENERAL_SETTINGS.FORM.REPLY_RULE.IDLE.HOURS', minutes / 60);
  }
  return t('GENERAL_SETTINGS.FORM.REPLY_RULE.IDLE.MINUTES', {
    count: minutes,
  });
};

const choices = computed(() =>
  [null, ...IDLE_CHOICES].map(minutes => ({
    value: minutes,
    label: choiceLabel(minutes),
  }))
);

const save = async settings => {
  isSaving.value = true;
  try {
    await updateAccount(settings, { silent: true });
    useAlert(t('GENERAL_SETTINGS.FORM.REPLY_RULE.API.SUCCESS'));
  } catch (error) {
    useAlert(t('GENERAL_SETTINGS.FORM.REPLY_RULE.API.ERROR'));
    isEnabled.value = isReplyRuleOn(currentAccount.value?.settings);
    idleMinutes.value = idleMinutesOf(currentAccount.value?.settings);
  } finally {
    isSaving.value = false;
  }
};

const onToggle = () => save({ reply_only_assignee: isEnabled.value });

const onPickIdle = minutes => {
  if (isSaving.value || minutes === idleMinutes.value) return;
  idleMinutes.value = minutes;
  save({ assignee_idle_minutes: minutes });
};
</script>

<template>
  <div
    class="flex flex-col w-full outline-1 outline outline-n-container rounded-xl bg-n-solid-2 divide-y divide-n-weak"
    data-testid="reply-rule-settings"
  >
    <div class="flex flex-col gap-2 items-start px-5 py-4">
      <div class="flex justify-between items-start gap-3 w-full">
        <h3 class="text-heading-2 text-n-slate-12 min-w-0 break-words">
          {{ t('GENERAL_SETTINGS.FORM.REPLY_RULE.TITLE') }}
        </h3>
        <Switch
          v-model="isEnabled"
          :disabled="isSaving"
          data-testid="reply-rule-switch"
          class="mt-1"
          @change="onToggle"
        />
      </div>
      <p class="mb-0 text-body-para text-n-slate-11 break-words">
        {{ t('GENERAL_SETTINGS.FORM.REPLY_RULE.NOTE') }}
      </p>
    </div>

    <div v-if="isEnabled" class="flex flex-col gap-2 px-5 py-4">
      <p class="mb-0 text-sm font-medium text-n-slate-12 break-words">
        {{ t('GENERAL_SETTINGS.FORM.REPLY_RULE.IDLE.LABEL') }}
      </p>
      <div
        role="radiogroup"
        :aria-label="t('GENERAL_SETTINGS.FORM.REPLY_RULE.IDLE.LABEL')"
        class="flex flex-wrap gap-2"
      >
        <button
          v-for="choice in choices"
          :key="String(choice.value)"
          type="button"
          role="radio"
          :aria-checked="choice.value === idleMinutes"
          :disabled="isSaving"
          :data-testid="`reply-rule-idle-${choice.value ?? 'off'}`"
          class="px-3 py-1.5 rounded-lg text-sm outline outline-1 transition-colors disabled:opacity-60"
          :class="
            choice.value === idleMinutes
              ? 'bg-n-brand text-white outline-n-brand'
              : 'bg-n-solid-1 text-n-slate-12 outline-n-weak hover:bg-n-alpha-2'
          "
          @click="onPickIdle(choice.value)"
        >
          {{ choice.label }}
        </button>
      </div>
      <p class="mb-0 text-xs text-n-slate-11 break-words">
        {{ t('GENERAL_SETTINGS.FORM.REPLY_RULE.IDLE.HELP') }}
      </p>
    </div>
  </div>
</template>

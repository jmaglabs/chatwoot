<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';

import Input from 'dashboard/components-next/input/Input.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import FieldError from '../templates/components/FieldError.vue';
import { ACTIONS, FALLBACK_ACTIONS, LIMITS } from './menuForm';

// "What happens" of a key or of the fallback: the action and, when it needs one, the team, person, menu, message
// (also the optional prompt of a voicemail) or external number (with the cost warning).
// Nothing comes chosen; changing the action clears the target.
const props = defineProps({
  step: { type: Object, required: true },
  idPrefix: { type: String, required: true },
  errorPrefix: { type: String, required: true },
  errors: { type: Object, default: () => ({}) },
  targets: { type: Object, required: true },
  allowRepeat: { type: Boolean, default: false },
});

const emit = defineEmits(['change']);
const { t } = useI18n();

const actionOptions = computed(() =>
  (props.allowRepeat ? ACTIONS : FALLBACK_ACTIONS).map(action => ({
    value: action,
    label: t(`CALL_MENUS.ACTIONS.${action}`),
  }))
);

const targetKind = computed(() =>
  ['team', 'agent', 'menu'].includes(props.step.action)
    ? props.step.action
    : null
);
const targetOptions = computed(() =>
  targetKind.value ? props.targets[targetKind.value] || [] : []
);
const EMPTY_KEYS = { team: 'NO_TEAMS', agent: 'NO_AGENTS', menu: 'NO_MENUS' };

const error = field => props.errors[`${props.errorPrefix}.${field}`] || '';

const fieldClass = field => [
  'w-full !mb-0 text-sm rounded-lg bg-n-surface-1 border-0 outline outline-1 -outline-offset-1',
  error(field) ? 'outline-n-ruby-8' : 'outline-n-weak',
];

const setAction = action => emit('change', { action, target_id: '' });
const setTarget = value =>
  emit('change', { target_id: value === '' ? '' : Number(value) });
const setMessage = message => emit('change', { message });
const setNumber = number => emit('change', { number });
</script>

<template>
  <div class="flex flex-col min-w-0 gap-3">
    <div
      class="flex flex-col min-w-0 gap-1"
      :data-has-error="!!error('action')"
    >
      <label
        :for="`${idPrefix}-action`"
        class="mb-0 text-sm font-medium text-n-slate-12"
      >
        {{ t('CALL_MENUS.FORM.ACTION') }}
      </label>
      <select
        :id="`${idPrefix}-action`"
        :value="step.action"
        :class="fieldClass('action')"
        data-test-id="call-menu-step-action"
        @change="setAction($event.target.value)"
      >
        <option value="" disabled>
          {{ t('CALL_MENUS.FORM.ACTION_PLACEHOLDER') }}
        </option>
        <option
          v-for="item in actionOptions"
          :key="item.value"
          :value="item.value"
        >
          {{ item.label }}
        </option>
      </select>
      <FieldError :message="error('action')" />
    </div>

    <div
      v-if="targetKind"
      class="flex flex-col min-w-0 gap-1"
      :data-has-error="!!error('target_id')"
    >
      <label
        :for="`${idPrefix}-target`"
        class="mb-0 text-sm font-medium text-n-slate-12"
      >
        {{ t(`CALL_MENUS.FORM.TARGET_${targetKind.toUpperCase()}`) }}
      </label>
      <select
        :id="`${idPrefix}-target`"
        :value="step.target_id"
        :class="fieldClass('target_id')"
        data-test-id="call-menu-step-target"
        @change="setTarget($event.target.value)"
      >
        <option value="" disabled>
          {{
            t(`CALL_MENUS.FORM.TARGET_${targetKind.toUpperCase()}_PLACEHOLDER`)
          }}
        </option>
        <option
          v-for="item in targetOptions"
          :key="item.value"
          :value="item.value"
        >
          {{ item.label }}
        </option>
      </select>
      <p
        v-if="!targetOptions.length"
        class="mb-0 text-sm text-n-amber-11"
        data-test-id="call-menu-step-no-targets"
      >
        {{ t(`CALL_MENUS.FORM.${EMPTY_KEYS[targetKind]}`) }}
      </p>
      <FieldError :message="error('target_id')" />
    </div>

    <div v-if="step.action === 'message'" :data-has-error="!!error('message')">
      <TextArea
        :id="`${idPrefix}-message`"
        :model-value="step.message"
        :label="t('CALL_MENUS.FORM.MESSAGE')"
        :placeholder="t('CALL_MENUS.FORM.MESSAGE_PLACEHOLDER')"
        :max-length="LIMITS.message"
        show-character-count
        auto-height
        :message="error('message')"
        :message-type="error('message') ? 'error' : 'info'"
        @update:model-value="setMessage"
      />
    </div>

    <div v-if="step.action === 'voicemail'" class="flex flex-col gap-1.5">
      <TextArea
        :id="`${idPrefix}-voicemail`"
        :model-value="step.message"
        :label="t('CALL_MENUS.FORM.VOICEMAIL_PROMPT')"
        :placeholder="t('CALL_MENUS.FORM.VOICEMAIL_PLACEHOLDER')"
        :max-length="LIMITS.message"
        show-character-count
        auto-height
        @update:model-value="setMessage"
      />
      <p
        class="mb-0 text-xs break-words text-n-slate-11"
        data-test-id="call-menu-step-voicemail-help"
      >
        {{ t('CALL_MENUS.FORM.VOICEMAIL_HELP') }}
      </p>
    </div>

    <div
      v-if="step.action === 'forward'"
      class="flex flex-col gap-1.5"
      :data-has-error="!!error('number')"
    >
      <Input
        :id="`${idPrefix}-number`"
        :model-value="step.number"
        type="tel"
        inputmode="tel"
        autocomplete="off"
        :label="t('CALL_MENUS.FORM.NUMBER')"
        :placeholder="t('CALL_MENUS.FORM.NUMBER_PLACEHOLDER')"
        :message="error('number')"
        :message-type="error('number') ? 'error' : 'info'"
        @update:model-value="setNumber"
      />
      <p
        class="p-2 mb-0 text-xs break-words rounded-lg bg-n-amber-3 text-n-amber-11"
        data-test-id="call-menu-step-forward-cost"
      >
        {{ t('CALL_MENUS.FORM.FORWARD_COST') }}
      </p>
    </div>
  </div>
</template>

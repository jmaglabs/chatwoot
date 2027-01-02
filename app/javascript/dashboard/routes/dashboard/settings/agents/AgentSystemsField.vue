<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import { useSystems } from 'dashboard/composables/useSystems';
import { DEFAULT_SYSTEMS, SYSTEM_NAMES } from 'dashboard/helper/systems';

// The systems a person opens after the login (AccountSystems on the server).
// An administrator always has all of them: the boxes only show it, and the
// choice made before stays for when the role goes back.
//
// The boxes are the systems of this installation, which are the ones of the
// administrator filling in the form: short links only show where they exist.
const props = defineProps({
  isAdministrator: {
    type: Boolean,
    default: false,
  },
});

const systems = defineModel({
  type: Array,
  default: () => [...DEFAULT_SYSTEMS],
});

const { t } = useI18n();
const { systems: installed } = useSystems();

const offered = computed(() =>
  SYSTEM_NAMES.filter(
    name => installed.value.includes(name) || systems.value.includes(name)
  )
);

const rows = computed(() =>
  offered.value.map(name => ({
    name,
    label: t(`ACCOUNT_SYSTEMS.NAMES.${name.toUpperCase()}`),
    hint: t(`ACCOUNT_SYSTEMS.DESCRIPTIONS.${name.toUpperCase()}`),
    isOn: props.isAdministrator || systems.value.includes(name),
  }))
);

const isMissing = computed(
  () => !props.isAdministrator && !systems.value.length
);

const toggle = (name, isOn) => {
  const chosen = isOn
    ? [...systems.value, name]
    : systems.value.filter(item => item !== name);
  systems.value = SYSTEM_NAMES.filter(item => chosen.includes(item));
};
</script>

<template>
  <fieldset class="w-full min-w-0 mb-4" data-agent-systems>
    <legend class="text-sm font-medium leading-7 text-n-slate-12">
      {{ t('ACCOUNT_SYSTEMS.AGENT_FORM.LABEL') }}
    </legend>
    <p class="mb-2 text-sm font-normal break-words text-n-slate-11">
      {{
        isAdministrator
          ? t('ACCOUNT_SYSTEMS.AGENT_FORM.ADMIN_HELP')
          : t('ACCOUNT_SYSTEMS.AGENT_FORM.HELP')
      }}
    </p>
    <div class="flex flex-col gap-2">
      <label
        v-for="row in rows"
        :key="row.name"
        class="flex items-start gap-3"
        :class="
          isAdministrator ? 'cursor-not-allowed opacity-60' : 'cursor-pointer'
        "
      >
        <Checkbox
          class="mt-0.5 shrink-0"
          :model-value="row.isOn"
          :disabled="isAdministrator"
          :data-agent-system="row.name"
          @update:model-value="toggle(row.name, $event)"
        />
        <span class="flex flex-col min-w-0 leading-5">
          <span class="text-sm font-medium break-words text-n-slate-12">
            {{ row.label }}
          </span>
          <span class="text-sm font-normal break-words text-n-slate-11">
            {{ row.hint }}
          </span>
        </span>
      </label>
    </div>
    <p
      v-if="isMissing"
      class="mt-2 mb-0 text-sm font-normal break-words text-n-ruby-11"
      role="alert"
      data-agent-systems-error
    >
      {{ t('ACCOUNT_SYSTEMS.AGENT_FORM.REQUIRED') }}
    </p>
  </fieldset>
</template>

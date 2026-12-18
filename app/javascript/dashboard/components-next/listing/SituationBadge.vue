<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';

import Icon from 'dashboard/components-next/icon/Icon.vue';
import { SITUATION_STYLES } from './situation';

const props = defineProps({
  situation: { type: String, required: true },
  type: { type: String, default: 'CONTACT' },
});

const { t } = useI18n();

const style = computed(() => SITUATION_STYLES[props.situation]);
const name = computed(() => props.situation.toUpperCase());
const hint = computed(() =>
  t(`LISTING.SITUATION.${name.value}.${props.type}_HINT`)
);
</script>

<template>
  <span
    v-if="style"
    v-tooltip="{ content: hint, triggers: ['hover', 'touch'] }"
    data-keep-row
    class="inline-flex items-center gap-1 px-2 py-0.5 rounded-full text-xs font-medium cursor-help"
    :class="style.badge"
  >
    <Icon :icon="style.icon" class="size-3 shrink-0" />
    {{ t(`LISTING.SITUATION.${name}.LABEL`) }}
  </span>
</template>
